import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'crypto_service.dart';

class _RegisteredVideoStream {
  final File encryptedFile;
  final String ivBase64;
  final int originalSizeBytes;
  final String mimeType;

  const _RegisteredVideoStream({
    required this.encryptedFile,
    required this.ivBase64,
    required this.originalSizeBytes,
    required this.mimeType,
  });
}

class _ByteRange {
  final int start;
  final int endInclusive;

  const _ByteRange(this.start, this.endInclusive);

  int get length => endInclusive - start + 1;
}

class LocalVideoServer {
  final CryptoService _cryptoService;
  final Map<String, _RegisteredVideoStream> _streams =
      <String, _RegisteredVideoStream>{};

  HttpServer? _server;
  Future<HttpServer>? _startingServer;

  LocalVideoServer({required this._cryptoService});

  bool get isRunning => _server != null;
  int? get port => _server?.port;
  int get activeStreamCount => _streams.length;

  Future<HttpServer> _ensureStarted() {
    final existing = _server;
    if (existing != null) {
      return Future<HttpServer>.value(existing);
    }
    return _startingServer ??= _startServer();
  }

  Future<HttpServer> _startServer() async {
    try {
      await _cryptoService.ensureInitialized();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen(
        (HttpRequest request) {
          unawaited(_handleRequest(request));
        },
        onError: (_) {},
      );
      _server = server;
      return server;
    } catch (_) {
      _startingServer = null;
      rethrow;
    }
  }

  Future<Uri> registerStream({
    required File encryptedFile,
    required String ivBase64,
    required int originalSizeBytes,
    required String mimeType,
  }) async {
    final server = await _ensureStarted();
    final tokenBytes = _cryptoService.generateRandomBytes(32);
    final token = base64UrlEncode(tokenBytes).replaceAll('=', '');
    final normalizedMime =
        mimeType.trim().isEmpty ? 'video/mp4' : mimeType.trim();

    _streams[token] = _RegisteredVideoStream(
      encryptedFile: encryptedFile,
      ivBase64: ivBase64,
      originalSizeBytes: originalSizeBytes,
      mimeType: normalizedMime,
    );

    return Uri(
      scheme: 'http',
      host: InternetAddress.loopbackIPv4.address,
      port: server.port,
      path: '/$token',
    );
  }

  void revokeStream(Uri uri) {
    if (uri.pathSegments.isEmpty) {
      return;
    }
    final token = uri.pathSegments.last;
    _streams.remove(token);
  }

  Future<void> stopAll() async {
    _streams.clear();
    final server = _server;
    _server = null;
    _startingServer = null;
    if (server != null) {
      await server.close(force: true);
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final response = request.response;
    try {
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        response.headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
        await response.close();
        return;
      }

      final segments = request.uri.pathSegments;
      if (segments.length != 1) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }

      final token = segments.first;
      final streamEntry = _streams[token];
      if (streamEntry == null || !await streamEntry.encryptedFile.exists()) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }

      final actualFileLength = await streamEntry.encryptedFile.length();
      final totalLength = streamEntry.originalSizeBytes > 0 &&
              streamEntry.originalSizeBytes <= actualFileLength
          ? streamEntry.originalSizeBytes
          : actualFileLength;

      response.headers.set(HttpHeaders.contentTypeHeader, streamEntry.mimeType);
      response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      response.headers.set(
        HttpHeaders.cacheControlHeader,
        'no-store, no-cache, must-revalidate',
      );
      response.headers.set('Pragma', 'no-cache');

      final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
      if (rangeHeader == null || rangeHeader.trim().isEmpty) {
        response.statusCode = HttpStatus.ok;
        response.contentLength = totalLength;
        if (request.method == 'HEAD') {
          await response.close();
          return;
        }
        await _streamRange(response, streamEntry, 0, totalLength);
        return;
      }

      final parsedRange = _parseSingleByteRange(rangeHeader, totalLength);
      if (parsedRange == null) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes */$totalLength',
        );
        await response.close();
        return;
      }

      response.statusCode = HttpStatus.partialContent;
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes ${parsedRange.start}-${parsedRange.endInclusive}/$totalLength',
      );
      response.contentLength = parsedRange.length;

      if (request.method == 'HEAD') {
        await response.close();
        return;
      }

      await _streamRange(
        response,
        streamEntry,
        parsedRange.start,
        parsedRange.endInclusive + 1,
      );
    } catch (_) {
      try {
        await response.close();
      } catch (_) {
        // Ignore errors when the player closes the socket during seek/cancel.
      }
    }
  }

  Future<void> _streamRange(
    HttpResponse response,
    _RegisteredVideoStream entry,
    int start,
    int endExclusive,
  ) async {
    try {
      await for (final chunk in _cryptoService.decryptFileStream(
        entry.encryptedFile,
        entry.ivBase64,
        start: start,
        endExclusive: endExclusive,
      )) {
        response.add(chunk);
        await response.flush();
      }
      await response.close();
    } catch (_) {
      try {
        await response.close();
      } catch (_) {
        // Client closed connection early (normal during video seek/stop).
      }
    }
  }

  static _ByteRange? _parseSingleByteRange(String header, int totalLength) {
    if (totalLength <= 0) {
      return null;
    }

    final trimmed = header.trim();
    if (!trimmed.toLowerCase().startsWith('bytes=')) {
      return null;
    }

    final spec = trimmed.substring(6).trim();
    if (spec.isEmpty || spec.contains(',')) {
      return null;
    }

    final dashIndex = spec.indexOf('-');
    if (dashIndex < 0) {
      return null;
    }

    final startPart = spec.substring(0, dashIndex).trim();
    final endPart = spec.substring(dashIndex + 1).trim();

    if (startPart.isEmpty) {
      // Suffix byte range: bytes=-<suffixLength>
      final suffixLength = int.tryParse(endPart);
      if (suffixLength == null || suffixLength <= 0) {
        return null;
      }
      final start =
          suffixLength >= totalLength ? 0 : totalLength - suffixLength;
      return _ByteRange(start, totalLength - 1);
    }

    final start = int.tryParse(startPart);
    if (start == null || start < 0 || start >= totalLength) {
      return null;
    }

    if (endPart.isEmpty) {
      return _ByteRange(start, totalLength - 1);
    }

    final requestedEnd = int.tryParse(endPart);
    if (requestedEnd == null || requestedEnd < start) {
      return null;
    }

    final clampedEnd =
        requestedEnd >= totalLength ? totalLength - 1 : requestedEnd;
    return _ByteRange(start, clampedEnd);
  }
}
