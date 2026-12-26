import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pointycastle/export.dart';

import 'secure_key_value_store.dart';

class CryptoService {
  static const int keyLengthBytes = 32; // AES-256
  static const int ivLengthBytes = 16; // 128-bit CTR nonce/IV
  static const int blockSizeBytes = 16;
  static const int defaultChunkSize = 64 * 1024; // 64 KB
  static const String _masterKeyStorageKey = 'kurs_converter_master_key_v1';

  final SecureKeyValueStore? _store;
  final Random _random = Random.secure();

  Uint8List? _masterKey;
  Future<void>? _initFuture;

  CryptoService({
    FlutterSecureStorage? storage,
    SecureKeyValueStore? store,
  }) : _store = store ?? FlutterSecureKeyValueStore(storage);

  CryptoService.withKey(Uint8List key) : _store = null {
    if (key.length != keyLengthBytes) {
      throw ArgumentError.value(
        key.length,
        'key.length',
        'AES-256 key must be exactly $keyLengthBytes bytes',
      );
    }
    _masterKey = Uint8List.fromList(key);
  }

  factory CryptoService.inMemory({Uint8List? key}) {
    if (key != null) {
      return CryptoService.withKey(key);
    }
    return CryptoService(store: InMemorySecureKeyValueStore());
  }

  Future<void> ensureInitialized() {
    if (_masterKey != null) {
      return Future<void>.value();
    }
    return _initFuture ??= _initializeKey();
  }

  Future<void> _initializeKey() async {
    try {
      final store = _store;
      if (store == null) {
        throw StateError('CryptoService has neither a key nor a backing store.');
      }

      final existingBase64 = await store.read(_masterKeyStorageKey);
      if (existingBase64 != null && existingBase64.isNotEmpty) {
        try {
          final decoded = base64Decode(existingBase64);
          if (decoded.length == keyLengthBytes) {
            _masterKey = Uint8List.fromList(decoded);
            return;
          }
        } on FormatException {
          // Regenerate if stored value was corrupted.
        }
      }

      final generated = generateRandomBytes(keyLengthBytes);
      await store.write(_masterKeyStorageKey, base64Encode(generated));
      _masterKey = generated;
    } catch (e) {
      _initFuture = null;
      rethrow;
    }
  }

  Uint8List generateRandomBytes(int length) {
    if (length < 0) {
      throw ArgumentError.value(length, 'length', 'Must be non-negative');
    }
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = _random.nextInt(256);
    }
    return bytes;
  }

  Future<({String ivBase64, int originalSize, int encryptedSize})>
      encryptFileStreaming(File source, File dest) async {
    await ensureInitialized();

    if (source.absolute.path == dest.absolute.path) {
      throw ArgumentError('Source and destination files must be different.');
    }
    if (!await source.exists()) {
      throw FileSystemException('Source file does not exist', source.path);
    }

    final iv = generateRandomBytes(ivLengthBytes);
    final cipher = _createCtrCipher(iv);

    await dest.parent.create(recursive: true);

    RandomAccessFile? inputRaf;
    RandomAccessFile? outputRaf;
    var totalBytes = 0;
    try {
      inputRaf = await source.open(mode: FileMode.read);
      outputRaf = await dest.open(mode: FileMode.write);

      final readBuf = Uint8List(defaultChunkSize);
      final outBuf = Uint8List(defaultChunkSize);

      while (true) {
        final bytesRead = await inputRaf.readInto(readBuf);
        if (bytesRead <= 0) {
          break;
        }
        cipher.processBytes(readBuf, 0, bytesRead, outBuf, 0);
        if (bytesRead == outBuf.length) {
          await outputRaf.writeFrom(outBuf);
        } else {
          await outputRaf.writeFrom(Uint8List.sublistView(outBuf, 0, bytesRead));
        }
        totalBytes += bytesRead;
      }

      await outputRaf.flush();
      return (
        ivBase64: base64Encode(iv),
        originalSize: totalBytes,
        encryptedSize: totalBytes,
      );
    } catch (_) {
      await _safeClose(outputRaf);
      outputRaf = null;
      await _safeDelete(dest);
      rethrow;
    } finally {
      await _safeClose(inputRaf);
      await _safeClose(outputRaf);
    }
  }

  Future<({String ivBase64, int originalSize, int encryptedSize})>
      encryptBytesToFile(Uint8List plainBytes, File dest) async {
    await ensureInitialized();

    final iv = generateRandomBytes(ivLengthBytes);
    final cipher = _createCtrCipher(iv);
    final encrypted = Uint8List(plainBytes.length);
    if (plainBytes.isNotEmpty) {
      cipher.processBytes(plainBytes, 0, plainBytes.length, encrypted, 0);
    }

    await dest.parent.create(recursive: true);
    await dest.writeAsBytes(encrypted, flush: true);

    return (
      ivBase64: base64Encode(iv),
      originalSize: plainBytes.length,
      encryptedSize: encrypted.length,
    );
  }

  Future<Uint8List> encryptBytesWithIvPrefix(Uint8List plainBytes) async {
    await ensureInitialized();

    final iv = generateRandomBytes(ivLengthBytes);
    final cipher = _createCtrCipher(iv);
    final output = Uint8List(ivLengthBytes + plainBytes.length);
    output.setRange(0, ivLengthBytes, iv);
    if (plainBytes.isNotEmpty) {
      cipher.processBytes(
        plainBytes,
        0,
        plainBytes.length,
        output,
        ivLengthBytes,
      );
    }
    return output;
  }

  Future<Uint8List> decryptBytesWithIvPrefix(Uint8List payload) async {
    await ensureInitialized();

    if (payload.length < ivLengthBytes) {
      throw const FormatException(
        'Encrypted payload is shorter than the 16-byte IV prefix.',
      );
    }

    final iv = Uint8List.sublistView(payload, 0, ivLengthBytes);
    final cipherLen = payload.length - ivLengthBytes;
    if (cipherLen == 0) {
      return Uint8List(0);
    }

    final cipher = _createCtrCipher(iv);
    final plain = Uint8List(cipherLen);
    cipher.processBytes(payload, ivLengthBytes, cipherLen, plain, 0);
    return plain;
  }

  Future<Uint8List> decryptFileToBytes(File source, String ivBase64) async {
    await ensureInitialized();

    final iv = _decodeIv(ivBase64);
    final encrypted = await source.readAsBytes();
    if (encrypted.isEmpty) {
      return Uint8List(0);
    }

    final cipher = _createCtrCipher(iv);
    final plain = Uint8List(encrypted.length);
    cipher.processBytes(encrypted, 0, encrypted.length, plain, 0);
    return plain;
  }

  Stream<Uint8List> decryptFileStream(
    File source,
    String ivBase64, {
    int start = 0,
    int? endExclusive,
    int chunkSize = defaultChunkSize,
  }) async* {
    if (start < 0) {
      throw RangeError.value(start, 'start', 'Start offset must be >= 0');
    }
    if (endExclusive != null && endExclusive < start) {
      throw RangeError.value(
        endExclusive,
        'endExclusive',
        'endExclusive ($endExclusive) must be >= start ($start)',
      );
    }
    if (chunkSize <= 0) {
      throw ArgumentError.value(chunkSize, 'chunkSize', 'Must be > 0');
    }

    await ensureInitialized();
    final iv = _decodeIv(ivBase64);
    final fileLength = await source.length();
    final effectiveEnd = endExclusive == null
        ? fileLength
        : (endExclusive > fileLength ? fileLength : endExclusive);

    if (start >= effectiveEnd || effectiveEnd <= 0) {
      return;
    }

    final blockIndex = start ~/ blockSizeBytes;
    final innerOffset = start % blockSizeBytes;
    final counterIv = deriveCounterIv(iv, blockIndex);
    final cipher = _createCtrCipher(counterIv);

    // Advance the keystream to the exact byte offset within the 16-byte block.
    for (var i = 0; i < innerOffset; i++) {
      cipher.returnByte(0);
    }

    RandomAccessFile? raf;
    try {
      raf = await source.open(mode: FileMode.read);
      await raf.setPosition(start);

      var remaining = effectiveEnd - start;
      final readBuf = Uint8List(chunkSize);

      while (remaining > 0) {
        final toRead = remaining < chunkSize ? remaining : chunkSize;
        final bytesRead = await raf.readInto(readBuf, 0, toRead);
        if (bytesRead <= 0) {
          break;
        }
        final outChunk = Uint8List(bytesRead);
        cipher.processBytes(readBuf, 0, bytesRead, outChunk, 0);
        remaining -= bytesRead;
        yield outChunk;
      }
    } finally {
      await _safeClose(raf);
    }
  }

  /// Adds [blockIndex] to the 128-bit big-endian [iv] counter with wrap-around,
  /// matching PointyCastle's [SICStreamCipher] / [CTRStreamCipher] counter step.
  static Uint8List deriveCounterIv(Uint8List iv, int blockIndex) {
    if (iv.length != ivLengthBytes) {
      throw ArgumentError.value(
        iv.length,
        'iv.length',
        'IV must be exactly $ivLengthBytes bytes',
      );
    }
    if (blockIndex < 0) {
      throw ArgumentError.value(
        blockIndex,
        'blockIndex',
        'blockIndex must be non-negative',
      );
    }

    final result = Uint8List.fromList(iv);
    var carry = blockIndex;
    for (var i = result.length - 1; i >= 0 && carry > 0; i--) {
      final sum = result[i] + (carry & 0xFF);
      result[i] = sum & 0xFF;
      carry = (carry >>> 8) + (sum >>> 8);
    }
    return result;
  }

  CTRStreamCipher _createCtrCipher(Uint8List iv) {
    final key = _masterKey;
    if (key == null) {
      throw StateError('CryptoService is not initialized.');
    }
    final cipher = CTRStreamCipher(AESEngine());
    cipher.init(
      true,
      ParametersWithIV<KeyParameter>(KeyParameter(key), iv),
    );
    return cipher;
  }

  Uint8List _decodeIv(String ivBase64) {
    final decoded = base64Decode(ivBase64);
    if (decoded.length != ivLengthBytes) {
      throw FormatException(
        'Invalid IV length: expected $ivLengthBytes bytes, got ${decoded.length}.',
      );
    }
    return Uint8List.fromList(decoded);
  }

  Future<void> _safeClose(RandomAccessFile? raf) async {
    if (raf == null) return;
    try {
      await raf.close();
    } catch (_) {
      // Ignore close errors during cleanup.
    }
  }

  Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore delete errors during cleanup.
    }
  }
}
