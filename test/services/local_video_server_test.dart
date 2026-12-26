import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/services/crypto_service.dart';
import 'package:kurs_converter/services/local_video_server.dart';
import 'package:path/path.dart' as p;

Uint8List _randomPayload(int length, {int seed = 11}) {
  final rng = Random(seed);
  final data = Uint8List(length);
  for (var i = 0; i < length; i++) {
    data[i] = rng.nextInt(256);
  }
  return data;
}

Future<Uint8List> _readResponseBytes(HttpClientResponse response) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in response) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}

void main() {
  late Directory tempDir;
  late CryptoService cryptoService;
  late LocalVideoServer server;
  late HttpClient client;
  late Uint8List originalBytes;
  late File encryptedFile;
  late String ivBase64;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kurs_video_srv_test_');
    cryptoService = CryptoService.withKey(_randomPayload(32, seed: 3));
    server = LocalVideoServer(cryptoService: cryptoService);
    client = HttpClient();

    originalBytes = _randomPayload(180005, seed: 99);
    encryptedFile = File(p.join(tempDir.path, 'video.dat'));
    final meta =
        await cryptoService.encryptBytesToFile(originalBytes, encryptedFile);
    ivBase64 = meta.ivBase64;
  });

  tearDown(() async {
    client.close(force: true);
    await server.stopAll();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('LocalVideoServer', () {
    test('binds strictly to 127.0.0.1 and serves full GET & HEAD accurately', () async {
      final uri = await server.registerStream(
        encryptedFile: encryptedFile,
        ivBase64: ivBase64,
        originalSizeBytes: originalBytes.length,
        mimeType: 'video/mp4',
      );

      expect(uri.scheme, 'http');
      expect(uri.host, '127.0.0.1');
      expect(uri.port, greaterThan(0));
      expect(uri.pathSegments.length, 1);

      // HEAD request
      final headReq = await client.headUrl(uri);
      final headRes = await headReq.close();
      final headBody = await _readResponseBytes(headRes);
      expect(headRes.statusCode, HttpStatus.ok);
      expect(headRes.headers.value(HttpHeaders.acceptRangesHeader), 'bytes');
      expect(headRes.headers.contentType?.mimeType, 'video/mp4');
      expect(
        headRes.headers.value(HttpHeaders.cacheControlHeader),
        contains('no-store'),
      );
      expect(headRes.contentLength, originalBytes.length);
      expect(headBody, isEmpty);

      // Full GET request
      final getReq = await client.getUrl(uri);
      final getRes = await getReq.close();
      final body = await _readResponseBytes(getRes);
      expect(getRes.statusCode, HttpStatus.ok);
      expect(getRes.contentLength, originalBytes.length);
      expect(body, originalBytes);

      // Zero plaintext temp files created in tempDir
      final filesOnDisk = tempDir.listSync().whereType<File>().toList();
      expect(filesOnDisk.length, 1);
      expect(filesOnDisk.single.path, encryptedFile.path);
    });

    test('handles HTTP Range requests (206 Partial Content) including non-aligned seeks, open-ended, suffix, and clamped end', () async {
      final uri = await server.registerStream(
        encryptedFile: encryptedFile,
        ivBase64: ivBase64,
        originalSizeBytes: originalBytes.length,
        mimeType: 'video/mp4',
      );
      final total = originalBytes.length;

      // 1. Explicit non-16-byte-aligned range crossing 64KB chunk boundary
      var req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=1337-70001');
      var res = await req.close();
      var body = await _readResponseBytes(res);
      expect(res.statusCode, HttpStatus.partialContent);
      expect(
        res.headers.value(HttpHeaders.contentRangeHeader),
        'bytes 1337-70001/$total',
      );
      expect(res.contentLength, 70001 - 1337 + 1);
      expect(body, originalBytes.sublist(1337, 70002));

      // 2. Open-ended range
      req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=150000-');
      res = await req.close();
      body = await _readResponseBytes(res);
      expect(res.statusCode, HttpStatus.partialContent);
      expect(
        res.headers.value(HttpHeaders.contentRangeHeader),
        'bytes 150000-${total - 1}/$total',
      );
      expect(body, originalBytes.sublist(150000));

      // 3. Suffix range
      req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=-512');
      res = await req.close();
      body = await _readResponseBytes(res);
      expect(res.statusCode, HttpStatus.partialContent);
      expect(
        res.headers.value(HttpHeaders.contentRangeHeader),
        'bytes ${total - 512}-${total - 1}/$total',
      );
      expect(body, originalBytes.sublist(total - 512));

      // 4. End beyond EOF gets clamped
      req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=${total - 10}-9999999');
      res = await req.close();
      body = await _readResponseBytes(res);
      expect(res.statusCode, HttpStatus.partialContent);
      expect(
        res.headers.value(HttpHeaders.contentRangeHeader),
        'bytes ${total - 10}-${total - 1}/$total',
      );
      expect(body, originalBytes.sublist(total - 10));

      // 5. HEAD with Range
      req = await client.headUrl(uri);
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=10-29');
      res = await req.close();
      body = await _readResponseBytes(res);
      expect(res.statusCode, HttpStatus.partialContent);
      expect(
        res.headers.value(HttpHeaders.contentRangeHeader),
        'bytes 10-29/$total',
      );
      expect(res.contentLength, 20);
      expect(body, isEmpty);
    });

    test('returns 416 on invalid/unsatisfiable ranges, 404 on invalid token, and 405 on POST', () async {
      final uri = await server.registerStream(
        encryptedFile: encryptedFile,
        ivBase64: ivBase64,
        originalSizeBytes: originalBytes.length,
        mimeType: 'video/mp4',
      );

      for (final badRange in <String>[
        'bytes=${originalBytes.length}-${originalBytes.length + 10}',
        'bytes=500-100',
        'bytes=abc-def',
        'items=0-10',
      ]) {
        final req = await client.getUrl(uri);
        req.headers.set(HttpHeaders.rangeHeader, badRange);
        final res = await req.close();
        await res.drain<void>();
        expect(
          res.statusCode,
          HttpStatus.requestedRangeNotSatisfiable,
          reason: 'Expected 416 for $badRange',
        );
        expect(
          res.headers.value(HttpHeaders.contentRangeHeader),
          'bytes */${originalBytes.length}',
        );
      }

      // Invalid token -> 404
      final badUri = uri.replace(path: '/non-existent-token');
      final notFoundReq = await client.getUrl(badUri);
      final notFoundRes = await notFoundReq.close();
      await notFoundRes.drain<void>();
      expect(notFoundRes.statusCode, HttpStatus.notFound);

      // POST -> 405
      final postReq = await client.postUrl(uri);
      final postRes = await postReq.close();
      await postRes.drain<void>();
      expect(postRes.statusCode, HttpStatus.methodNotAllowed);
    });

    test('revokeStream invalidates URL and stopAll shuts down server cleanly', () async {
      final uri = await server.registerStream(
        encryptedFile: encryptedFile,
        ivBase64: ivBase64,
        originalSizeBytes: originalBytes.length,
        mimeType: 'video/mp4',
      );

      server.revokeStream(uri);
      final revokedReq = await client.getUrl(uri);
      final revokedRes = await revokedReq.close();
      await revokedRes.drain<void>();
      expect(revokedRes.statusCode, HttpStatus.notFound);

      final uri2 = await server.registerStream(
        encryptedFile: encryptedFile,
        ivBase64: ivBase64,
        originalSizeBytes: originalBytes.length,
        mimeType: 'video/mp4',
      );
      await server.stopAll();
      expect(server.isRunning, isFalse);
      expect(server.activeStreamCount, 0);

      final freshClient = HttpClient();
      try {
        await expectLater(
          () async {
            final req = await freshClient.getUrl(uri2);
            await req.close();
          },
          throwsA(anyOf(isA<SocketException>(), isA<HttpException>())),
        );
      } finally {
        freshClient.close(force: true);
      }

      // Verify server restarts cleanly after stopAll()
      final restartedUri = await server.registerStream(
        encryptedFile: encryptedFile,
        ivBase64: ivBase64,
        originalSizeBytes: originalBytes.length,
        mimeType: 'video/mp4',
      );
      final restartClient = HttpClient();
      try {
        final req = await restartClient.getUrl(restartedUri);
        req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-15');
        final res = await req.close();
        final body = await _readResponseBytes(res);
        expect(res.statusCode, HttpStatus.partialContent);
        expect(body, originalBytes.sublist(0, 16));
      } finally {
        restartClient.close(force: true);
      }
    });
  });
}
