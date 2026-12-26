import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/services/crypto_service.dart';
import 'package:kurs_converter/services/secure_key_value_store.dart';
import 'package:path/path.dart' as p;
import 'package:pointycastle/export.dart';

Uint8List _deterministicBytes(int length, {int seed = 42}) {
  final rng = Random(seed);
  final out = Uint8List(length);
  for (var i = 0; i < length; i++) {
    out[i] = rng.nextInt(256);
  }
  return out;
}

Future<Uint8List> _collectStream(Stream<Uint8List> stream) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in stream) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kurs_crypto_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('CryptoService', () {
    test('validates 32-byte key length in withKey constructor', () {
      expect(() => CryptoService.withKey(Uint8List(16)), throwsArgumentError);
      expect(() => CryptoService.withKey(Uint8List(31)), throwsArgumentError);
      expect(() => CryptoService.withKey(Uint8List(33)), throwsArgumentError);

      final valid = CryptoService.withKey(_deterministicBytes(32));
      expect(valid.ensureInitialized(), completes);
    });

    test('persists generated 256-bit master key in backing store', () async {
      final store = InMemorySecureKeyValueStore();
      final service1 = CryptoService(store: store);
      final plain = _deterministicBytes(1024, seed: 7);
      final file = File(p.join(tempDir.path, 'secret.dat'));

      final meta = await service1.encryptBytesToFile(plain, file);

      // Re-instantiate with the same backing store to verify persisted key decrypts.
      final service2 = CryptoService(store: store);
      final decrypted = await service2.decryptFileToBytes(file, meta.ivBase64);
      expect(decrypted, plain);
    });

    test('encryptBytesToFile uses unique random IV per file and round-trips edge sizes', () async {
      final crypto = CryptoService.withKey(_deterministicBytes(32, seed: 1));

      for (final size in <int>[0, 1, 15, 16, 17, 31, 32, 4099]) {
        final plain = _deterministicBytes(size, seed: size + 5);
        final fileA = File(p.join(tempDir.path, 'a_$size.dat'));
        final fileB = File(p.join(tempDir.path, 'b_$size.dat'));

        final metaA = await crypto.encryptBytesToFile(plain, fileA);
        final metaB = await crypto.encryptBytesToFile(plain, fileB);

        expect(metaA.originalSize, size);
        expect(metaA.encryptedSize, size);
        expect(metaA.ivBase64, isNot(metaB.ivBase64));

        if (size > 0) {
          final rawA = await fileA.readAsBytes();
          final rawB = await fileB.readAsBytes();
          expect(rawA, isNot(plain));
          expect(rawA, isNot(rawB));
        }

        expect(await crypto.decryptFileToBytes(fileA, metaA.ivBase64), plain);
        expect(await crypto.decryptFileToBytes(fileB, metaB.ivBase64), plain);
      }
    });

    test('encryptFileStreaming handles multi-chunk files and matches full decryption', () async {
      final crypto = CryptoService.withKey(_deterministicBytes(32, seed: 9));
      final plain = _deterministicBytes(300123, seed: 101);
      final srcFile = File(p.join(tempDir.path, 'plain_video.bin'));
      final encFile = File(p.join(tempDir.path, 'encrypted_video.dat'));
      await srcFile.writeAsBytes(plain, flush: true);

      final meta = await crypto.encryptFileStreaming(srcFile, encFile);
      expect(meta.originalSize, plain.length);
      expect(meta.encryptedSize, plain.length);

      final rawEncrypted = await encFile.readAsBytes();
      expect(rawEncrypted.length, plain.length);
      expect(rawEncrypted, isNot(plain));

      final fullDecrypted =
          await crypto.decryptFileToBytes(encFile, meta.ivBase64);
      expect(fullDecrypted, plain);

      final streamedDecrypted = await _collectStream(
        crypto.decryptFileStream(encFile, meta.ivBase64),
      );
      expect(streamedDecrypted, plain);
    });

    test('decryptFileStream supports exact random-access byte ranges across arbitrary non-16-byte-aligned boundaries', () async {
      final crypto = CryptoService.withKey(_deterministicBytes(32, seed: 55));
      final plain = _deterministicBytes(210007, seed: 77);
      final srcFile = File(p.join(tempDir.path, 'range_src.bin'));
      final encFile = File(p.join(tempDir.path, 'range_enc.dat'));
      await srcFile.writeAsBytes(plain, flush: true);

      final meta = await crypto.encryptFileStreaming(srcFile, encFile);

      final ranges = <(int, int?)>[
        (0, 1),
        (0, 15),
        (0, 16),
        (0, 17),
        (1, 15),
        (1, 16),
        (1, 33),
        (15, 17),
        (15, 65537),
        (17, 65543),
        (65535, 65537),
        (65536, 131072),
        (131073, 200005),
        (plain.length - 19, plain.length),
        (plain.length - 1, plain.length),
        (plain.length - 7, null),
        (plain.length - 5, plain.length + 500),
        (plain.length, plain.length),
        (plain.length + 10, null),
      ];

      for (final (start, endExclusive) in ranges) {
        final actual = await _collectStream(
          crypto.decryptFileStream(
            encFile,
            meta.ivBase64,
            start: start,
            endExclusive: endExclusive,
          ),
        );

        final clampedStart = start > plain.length ? plain.length : start;
        final clampedEnd = endExclusive == null
            ? plain.length
            : (endExclusive > plain.length ? plain.length : endExclusive);
        final expected = clampedStart >= clampedEnd
            ? Uint8List(0)
            : plain.sublist(clampedStart, clampedEnd);

        expect(
          actual,
          expected,
          reason: 'Mismatch for range [$start, $endExclusive)',
        );
      }
    });

    test('CTR counter arithmetic handles 128-bit multi-byte carry rollover accurately', () async {
      final key = _deterministicBytes(32, seed: 123);
      final crypto = CryptoService.withKey(key);

      // IV near a multi-byte carry boundary: bytes 14 & 15 are 0xFF, 0xFE.
      final iv = Uint8List.fromList(<int>[
        0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08,
        0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0xFF, 0xFE,
      ]);
      final ivBase64 = base64Encode(iv);

      // 6000 bytes = 375 blocks, crossing both byte-15 and byte-14 carries!
      final plain = _deterministicBytes(6000, seed: 321);
      final cipher = CTRStreamCipher(AESEngine())
        ..init(true, ParametersWithIV<KeyParameter>(KeyParameter(key), iv));
      final encrypted = Uint8List(plain.length);
      cipher.processBytes(plain, 0, plain.length, encrypted, 0);

      final encFile = File(p.join(tempDir.path, 'carry_test.dat'));
      await encFile.writeAsBytes(encrypted, flush: true);

      // Verify counter carry helper directly.
      expect(
        CryptoService.deriveCounterIv(iv, 2),
        Uint8List.fromList(<int>[
          0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08,
          0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0F, 0x00, 0x00,
        ]),
      );

      // Verify random-access decryption across the carry boundary.
      for (final (start, end) in <(int, int)>[
        (0, 64),
        (29, 67),
        (32, 99),
        (4093, 5999),
      ]) {
        final slice = await _collectStream(
          crypto.decryptFileStream(
            encFile,
            ivBase64,
            start: start,
            endExclusive: end,
          ),
        );
        expect(slice, plain.sublist(start, end));
      }
    });

    test('encryptBytesWithIvPrefix and decryptBytesWithIvPrefix round-trip and reject truncated data', () async {
      final crypto = CryptoService.withKey(_deterministicBytes(32, seed: 88));
      final plain = Uint8List.fromList(utf8.encode('{"items":["secret.jpg"]}'));

      final encrypted = await crypto.encryptBytesWithIvPrefix(plain);
      expect(encrypted.length, plain.length + CryptoService.ivLengthBytes);
      expect(utf8.decode(encrypted, allowMalformed: true), isNot(contains('secret.jpg')));

      final decrypted = await crypto.decryptBytesWithIvPrefix(encrypted);
      expect(decrypted, plain);

      expect(
        () => crypto.decryptBytesWithIvPrefix(Uint8List(8)),
        throwsFormatException,
      );
    });
  });
}
