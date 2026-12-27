import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/services/crypto_service.dart';
import 'package:kurs_converter/services/local_video_server.dart';
import 'package:kurs_converter/services/vault_storage_service.dart';
import 'package:path/path.dart' as p;
import 'package:photo_manager/photo_manager.dart';

class _PassThroughHttpOverrides extends HttpOverrides {}

class _FakeAssetEntity extends AssetEntity {
  final File? _originFile;
  final Uint8List? _thumbBytes;

  _FakeAssetEntity({
    required super.id,
    required super.typeInt,
    required super.width,
    required super.height,
    super.duration = 0,
    super.title,
    super.mimeType,
    this._originFile,
    this._thumbBytes,
  });

  @override
  Future<File?> get originFile async => _originFile;

  @override
  Future<Uint8List?> thumbnailDataWithSize(
    ThumbnailSize size, {
    ThumbnailFormat format = ThumbnailFormat.jpeg,
    int quality = 100,
    PMProgressHandler? progressHandler,
    PMCancelToken? cancelToken,
    int frame = 0,
  }) async =>
      _thumbBytes;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late Directory sourceDir;
  late Uint8List fixedKey;
  late CryptoService cryptoService;
  late LocalVideoServer videoServer;
  late VaultStorageService storageService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kurs_vault_storage_');
    sourceDir = await Directory.systemTemp.createTemp('kurs_vault_src_');
    fixedKey = Uint8List.fromList(List<int>.generate(32, (i) => (i * 7 + 3) & 0xFF));
    cryptoService = CryptoService.withKey(fixedKey);
    videoServer = LocalVideoServer(cryptoService: cryptoService);
    storageService = VaultStorageService(
      cryptoService: cryptoService,
      localVideoServer: videoServer,
      baseDirectory: tempDir,
    );
  });

  tearDown(() async {
    await storageService.stopAllVideoStreams();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel(VaultStorageService.mediaExportChannelName),
      null,
    );
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
    if (await sourceDir.exists()) {
      await sourceDir.delete(recursive: true);
    }
  });

  group('VaultStorageService', () {
    test('init creates vault directories and .nomedia files in vault, pribadi, and other', () async {
      await storageService.init();

      expect(await Directory(p.join(tempDir.path, 'vault')).exists(), isTrue);
      expect(
        await Directory(p.join(tempDir.path, 'vault', 'pribadi')).exists(),
        isTrue,
      );
      expect(
        await Directory(p.join(tempDir.path, 'vault', 'other')).exists(),
        isTrue,
      );

      expect(
        await File(p.join(tempDir.path, 'vault', '.nomedia')).exists(),
        isTrue,
      );
      expect(
        await File(p.join(tempDir.path, 'vault', 'pribadi', '.nomedia')).exists(),
        isTrue,
      );
      expect(
        await File(p.join(tempDir.path, 'vault', 'other', '.nomedia')).exists(),
        isTrue,
      );

      final emptyStats = await storageService.getStorageStats();
      expect(emptyStats.totalBytes, 0);
      expect(emptyStats.totalItems, 0);
    });

    test('encrypts files, thumbnails, and metadata index.dat and persists across reload', () async {
      await storageService.init();

      final photoBytes = Uint8List.fromList(
        utf8.encode('SUPER_SECRET_PHOTO_CONTENT_' * 200),
      );
      final thumbBytes = Uint8List.fromList(
        utf8.encode('THUMB_JPEG_BYTES_1234567890'),
      );
      final srcPhoto = File(p.join(sourceDir.path, 'passport_scan.jpg'));
      await srcPhoto.writeAsBytes(photoBytes, flush: true);

      final imported = await storageService.importFile(
        sourceFile: srcPhoto,
        category: VaultCategory.pribadi,
        mediaType: VaultMediaType.image,
        originalName: 'passport_scan.jpg',
        mimeType: 'image/jpeg',
        thumbnailBytes: thumbBytes,
        width: 1200,
        height: 800,
      );

      // Verify on-disk encrypted file does NOT contain plaintext
      final encFile = File(
        p.join(tempDir.path, 'vault', 'pribadi', imported.encryptedFileName),
      );
      expect(await encFile.exists(), isTrue);
      final encFileBytes = await encFile.readAsBytes();
      expect(encFileBytes, isNot(photoBytes));
      expect(
        utf8.decode(encFileBytes, allowMalformed: true),
        isNot(contains('SUPER_SECRET_PHOTO_CONTENT')),
      );

      // Verify encrypted index.dat does NOT expose original filename or JSON in plaintext
      final indexFile = File(p.join(tempDir.path, 'vault', 'index.dat'));
      expect(await indexFile.exists(), isTrue);
      final rawIndex = await indexFile.readAsBytes();
      expect(
        utf8.decode(rawIndex, allowMalformed: true),
        isNot(contains('passport_scan.jpg')),
      );

      // Verify decrypting image & thumbnail matches exact bytes
      expect(await storageService.readImageBytes(imported), photoBytes);
      expect(await storageService.readThumbnailBytes(imported), thumbBytes);

      // Reload into a brand new VaultStorageService instance with same key & directory
      final reloadedCrypto = CryptoService.withKey(fixedKey);
      final reloadedVideoSrv = LocalVideoServer(cryptoService: reloadedCrypto);
      final reloadedStorage = VaultStorageService(
        cryptoService: reloadedCrypto,
        localVideoServer: reloadedVideoSrv,
        baseDirectory: tempDir,
      );
      await reloadedStorage.init();

      final pribadiItems = await reloadedStorage.listItems(VaultCategory.pribadi);
      final otherItems = await reloadedStorage.listItems(VaultCategory.other);
      expect(pribadiItems.length, 1);
      expect(otherItems, isEmpty);
      expect(pribadiItems.single, imported);
      expect(await reloadedStorage.readImageBytes(pribadiItems.single), photoBytes);
      expect(await reloadedStorage.readThumbnailBytes(pribadiItems.single), thumbBytes);
      await reloadedStorage.stopAllVideoStreams();
    });

    test('moveItem, deleteItemPermanently, video streaming, and getStorageStats work accurately', () async {
      await storageService.init();

      final imgData = Uint8List.fromList(List<int>.generate(4096, (i) => i % 251));
      final imgThumb = Uint8List.fromList(List<int>.generate(512, (i) => (i * 3) % 255));
      final vidData = Uint8List.fromList(List<int>.generate(150000, (i) => (i * 13) % 256));
      final vidThumb = Uint8List.fromList(List<int>.generate(768, (i) => (i * 5) % 255));

      final imgSrc = File(p.join(sourceDir.path, 'img1.png'));
      final vidSrc = File(p.join(sourceDir.path, 'clip1.mp4'));
      await imgSrc.writeAsBytes(imgData, flush: true);
      await vidSrc.writeAsBytes(vidData, flush: true);

      final item1 = await storageService.importFile(
        sourceFile: imgSrc,
        category: VaultCategory.pribadi,
        mediaType: VaultMediaType.image,
        thumbnailBytes: imgThumb,
        importedAt: DateTime.utc(2026, 12, 26, 10, 0, 0),
      );
      final item2 = await storageService.importFile(
        sourceFile: vidSrc,
        category: VaultCategory.other,
        mediaType: VaultMediaType.video,
        thumbnailBytes: vidThumb,
        durationMs: 12500,
        importedAt: DateTime.utc(2026, 12, 26, 10, 5, 0),
      );

      // Verify stats before move
      var stats = await storageService.getStorageStats();
      expect(stats.totalItems, 2);
      expect(stats.pribadiItems, 1);
      expect(stats.otherItems, 1);
      expect(stats.imageCount, 1);
      expect(stats.videoCount, 1);
      expect(stats.pribadiBytes, imgData.length + imgThumb.length);
      expect(stats.otherBytes, vidData.length + vidThumb.length);
      expect(stats.totalBytes, stats.pribadiBytes + stats.otherBytes);

      // Stream encrypted video through loopback server (bypass TestWidgetsFlutterBinding HTTP mock)
      final streamUri = await storageService.openVideoStreamUrl(item2);
      await HttpOverrides.runWithHttpOverrides(() async {
        final httpClient = HttpClient();
        try {
          final req = await httpClient.getUrl(streamUri);
          req.headers.set(HttpHeaders.rangeHeader, 'bytes=1000-2999');
          final res = await req.close();
          final builder = BytesBuilder(copy: false);
          await for (final chunk in res) {
            builder.add(chunk);
          }
          expect(res.statusCode, HttpStatus.partialContent);
          expect(builder.takeBytes(), vidData.sublist(1000, 3000));
        } finally {
          httpClient.close(force: true);
          storageService.closeVideoStreamUrl(streamUri);
        }
      }, _PassThroughHttpOverrides());

      // Move item1 from pribadi -> other
      final movedItem1 = await storageService.moveItem(item1, VaultCategory.other);
      expect(movedItem1.category, VaultCategory.other);
      expect(
        await File(p.join(tempDir.path, 'vault', 'pribadi', item1.encryptedFileName)).exists(),
        isFalse,
      );
      expect(
        await File(p.join(tempDir.path, 'vault', 'other', item1.encryptedFileName)).exists(),
        isTrue,
      );
      expect(
        await File(p.join(tempDir.path, 'vault', 'other', item1.encryptedThumbName!)).exists(),
        isTrue,
      );
      expect(await storageService.readImageBytes(movedItem1), imgData);
      expect(await storageService.readThumbnailBytes(movedItem1), imgThumb);

      stats = await storageService.getStorageStats();
      expect(stats.pribadiItems, 0);
      expect(stats.otherItems, 2);
      expect(stats.pribadiBytes, 0);
      expect(stats.otherBytes, imgData.length + imgThumb.length + vidData.length + vidThumb.length);

      // Delete item2 permanently
      await storageService.deleteItemPermanently(item2);
      expect(
        await File(p.join(tempDir.path, 'vault', 'other', item2.encryptedFileName)).exists(),
        isFalse,
      );
      expect(
        await File(p.join(tempDir.path, 'vault', 'other', item2.encryptedThumbName!)).exists(),
        isFalse,
      );

      final remaining = await storageService.listAllItems();
      expect(remaining.length, 1);
      expect(remaining.single.id, movedItem1.id);

      stats = await storageService.getStorageStats();
      expect(stats.totalItems, 1);
      expect(stats.videoCount, 0);
      expect(stats.imageCount, 1);
      expect(stats.totalBytes, imgData.length + imgThumb.length);
    });

    test('exportItemToGallery streams decrypted bytes via injected handler and MethodChannel protocol', () async {
      // 1. Custom exportHandler test
      final payload = Uint8List.fromList(
        List<int>.generate(600 * 1024 + 123, (i) => (i * 17) & 0xFF),
      );
      final srcFile = File(p.join(sourceDir.path, 'holiday.mp4'));
      await srcFile.writeAsBytes(payload, flush: true);

      final exportedChunks = BytesBuilder(copy: false);
      var chunkCount = 0;
      final customStorage = VaultStorageService(
        cryptoService: cryptoService,
        localVideoServer: videoServer,
        baseDirectory: tempDir,
        exportHandler: (item, stream) async {
          await for (final chunk in stream) {
            chunkCount++;
            expect(chunk.length, lessThanOrEqualTo(VaultStorageService.exportChunkSizeBytes));
            exportedChunks.add(chunk);
          }
          return 'Movies/Restored/${item.originalName}';
        },
      );

      final item = await customStorage.importFile(
        sourceFile: srcFile,
        category: VaultCategory.pribadi,
        mediaType: VaultMediaType.video,
        originalName: 'holiday.mp4',
      );

      final customPath = await customStorage.exportItemToGallery(item);
      expect(customPath, 'Movies/Restored/holiday.mp4');
      expect(chunkCount, greaterThanOrEqualTo(3)); // > 600KB in 256KB chunks
      expect(exportedChunks.takeBytes(), payload);

      // 2. MethodChannel('com.kursconverter.app/media_export') protocol test (success)
      final channelLog = <String>[];
      final receivedViaChannel = BytesBuilder(copy: false);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel(VaultStorageService.mediaExportChannelName),
        (MethodCall call) async {
          channelLog.add(call.method);
          final args = Map<String, dynamic>.from(call.arguments as Map);
          switch (call.method) {
            case 'beginExport':
              expect(args['displayName'], 'holiday.mp4');
              expect(args['mimeType'], 'video/mp4');
              expect(args['isVideo'], isTrue);
              return 'session-42';
            case 'writeExportChunk':
              expect(args['sessionId'], 'session-42');
              receivedViaChannel.add(args['bytes'] as Uint8List);
              return true;
            case 'finishExport':
              expect(args['sessionId'], 'session-42');
              return 'content://media/external/video/media/99';
            default:
              return null;
          }
        },
      );

      final channelResult = await storageService.exportItemToGallery(item);
      expect(channelResult, 'content://media/external/video/media/99');
      expect(channelLog.first, 'beginExport');
      expect(channelLog.last, 'finishExport');
      expect(
        channelLog.where((m) => m == 'writeExportChunk').length,
        greaterThanOrEqualTo(3),
      );
      expect(receivedViaChannel.takeBytes(), payload);

      // 3. MethodChannel abortExport on mid-stream failure
      var abortedSessionId = '';
      var writeAttempts = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel(VaultStorageService.mediaExportChannelName),
        (MethodCall call) async {
          final args = Map<String, dynamic>.from(call.arguments as Map);
          switch (call.method) {
            case 'beginExport':
              return 'session-err';
            case 'writeExportChunk':
              writeAttempts++;
              if (writeAttempts == 2) {
                throw PlatformException(code: 'DISK_FULL', message: 'No space');
              }
              return true;
            case 'abortExport':
              abortedSessionId = args['sessionId'] as String;
              return true;
            default:
              return null;
          }
        },
      );

      await expectLater(
        () => storageService.exportItemToGallery(item),
        throwsA(isA<PlatformException>()),
      );
      expect(abortedSessionId, 'session-err');
    });

    test('deleteOriginalAssets handles empty list and custom deleter cleanly', () async {
      List<String>? receivedIds;
      final svc = VaultStorageService(
        cryptoService: cryptoService,
        localVideoServer: videoServer,
        baseDirectory: tempDir,
        originalAssetDeleter: (ids) async {
          receivedIds = ids;
          return true;
        },
      );

      expect(await svc.deleteOriginalAssets(const <String>[]), isTrue);
      expect(receivedIds, isNull);

      expect(await svc.deleteOriginalAssets(<String>['101', '102']), isTrue);
      expect(receivedIds, <String>['101', '102']);
    });

    test('importAssets encrypts valid photo & video assets, reports progress, and skips invalid assets cleanly', () async {
      await storageService.init();

      final photoFile = File(p.join(sourceDir.path, 'trip.jpg'));
      final videoFile = File(p.join(sourceDir.path, 'movie.mp4'));
      final photoBytes = Uint8List.fromList(<int>[1, 2, 3, 4, 5, 6, 7, 8]);
      final videoBytes = Uint8List.fromList(List<int>.generate(2048, (i) => i & 0xFF));
      final thumbBytes = Uint8List.fromList(<int>[9, 8, 7, 6]);
      await photoFile.writeAsBytes(photoBytes, flush: true);
      await videoFile.writeAsBytes(videoBytes, flush: true);

      final assets = <AssetEntity>[
        _FakeAssetEntity(
          id: 'asset-photo-1',
          typeInt: AssetType.image.index,
          width: 800,
          height: 600,
          title: 'trip.jpg',
          mimeType: 'image/jpeg',
          originFile: photoFile,
          thumbBytes: thumbBytes,
        ),
        _FakeAssetEntity(
          id: 'asset-missing-2',
          typeInt: AssetType.image.index,
          width: 100,
          height: 100,
          title: 'missing.jpg',
          originFile: null,
        ),
        _FakeAssetEntity(
          id: 'asset-video-3',
          typeInt: AssetType.video.index,
          width: 1920,
          height: 1080,
          duration: 84, // seconds -> should become 84000 ms
          title: 'movie.mp4',
          mimeType: 'video/mp4',
          originFile: videoFile,
          thumbBytes: thumbBytes,
        ),
      ];

      final progressSteps = <(int, int)>[];
      final result = await storageService.importAssets(
        assets: assets,
        category: VaultCategory.pribadi,
        onProgress: (done, total) => progressSteps.add((done, total)),
      );

      expect(progressSteps, <(int, int)>[(1, 3), (2, 3), (3, 3)]);
      expect(result.failedCount, 1);
      expect(result.importedItems.length, 2);
      expect(result.sourceAssetIds, <String>['asset-photo-1', 'asset-video-3']);

      final importedPhoto = result.importedItems.firstWhere(
        (item) => item.mediaType == VaultMediaType.image,
      );
      final importedVideo = result.importedItems.firstWhere(
        (item) => item.mediaType == VaultMediaType.video,
      );
      expect(importedPhoto.originalName, 'trip.jpg');
      expect(importedVideo.durationMs, 84000);
      expect(await storageService.readImageBytes(importedPhoto), photoBytes);
      expect(await storageService.readThumbnailBytes(importedPhoto), thumbBytes);
      expect((await storageService.listItems(VaultCategory.pribadi)).length, 2);
    });

    test('custom VaultAlbums persist encrypted in index.dat and support create, rename, move, and delete modes', () async {
      await storageService.init();

      final album1 = await storageService.createAlbum(
        name: 'Dokumen Bank',
        category: VaultCategory.pribadi,
      );
      final reused = await storageService.findOrCreateAlbum(
        name: 'dokumen bank',
        category: VaultCategory.pribadi,
      );
      expect(reused.id, album1.id);

      final albumOther = await storageService.createAlbum(
        name: 'WhatsApp Backup',
        category: VaultCategory.other,
      );

      final src1 = File(p.join(sourceDir.path, 'doc1.jpg'));
      final src2 = File(p.join(sourceDir.path, 'doc2.jpg'));
      await src1.writeAsBytes(Uint8List.fromList(<int>[10, 20, 30, 40]), flush: true);
      await src2.writeAsBytes(Uint8List.fromList(<int>[50, 60, 70, 80]), flush: true);

      final item1 = await storageService.importFile(
        sourceFile: src1,
        category: VaultCategory.pribadi,
        mediaType: VaultMediaType.image,
        albumId: album1.id,
      );
      final item2 = await storageService.importFile(
        sourceFile: src2,
        category: VaultCategory.pribadi,
        mediaType: VaultMediaType.image,
        albumId: album1.id,
      );

      // Verify album names are encrypted inside index.dat (zero plaintext leak).
      final rawIndex = await File(p.join(tempDir.path, 'vault', 'index.dat')).readAsBytes();
      final decodedRaw = utf8.decode(rawIndex, allowMalformed: true);
      expect(decodedRaw, isNot(contains('Dokumen Bank')));
      expect(decodedRaw, isNot(contains('WhatsApp Backup')));

      // Rename album and move item2 across categories into albumOther.
      final renamed = await storageService.renameAlbum(album1.id, 'Dokumen KTP');
      expect(renamed.name, 'Dokumen KTP');

      final movedItem2 = await storageService.moveItemToAlbum(item2, albumOther.id);
      expect(movedItem2.category, VaultCategory.other);
      expect(movedItem2.albumId, albumOther.id);
      expect(
        await File(p.join(tempDir.path, 'vault', 'other', item2.encryptedFileName)).exists(),
        isTrue,
      );

      // Reload fresh service instance and verify albums + memberships survive.
      final reloadedCrypto = CryptoService.withKey(fixedKey);
      final reloadedSrv = VaultStorageService(
        cryptoService: reloadedCrypto,
        localVideoServer: LocalVideoServer(cryptoService: reloadedCrypto),
        baseDirectory: tempDir,
      );
      await reloadedSrv.init();

      final loadedPribadiAlbums = await reloadedSrv.listAlbums(VaultCategory.pribadi);
      expect(loadedPribadiAlbums.single.name, 'Dokumen KTP');
      expect((await reloadedSrv.listItemsInAlbum(album1.id)).map((e) => e.id), <String>[item1.id]);
      expect((await reloadedSrv.listItemsInAlbum(albumOther.id)).map((e) => e.id), <String>[item2.id]);

      // Delete album1 keeping media -> item1 remains in Pribadi with albumId == null.
      await reloadedSrv.deleteAlbum(album1.id, deleteItems: false);
      expect(await reloadedSrv.listAlbums(VaultCategory.pribadi), isEmpty);
      final remainingPribadi = await reloadedSrv.listItems(VaultCategory.pribadi);
      expect(remainingPribadi.single.id, item1.id);
      expect(remainingPribadi.single.albumId, isNull);

      // Delete albumOther with deleteItems: true -> item2 deleted permanently from disk.
      await reloadedSrv.deleteAlbum(albumOther.id, deleteItems: true);
      expect(await reloadedSrv.listItems(VaultCategory.other), isEmpty);
      expect(
        await File(p.join(tempDir.path, 'vault', 'other', item2.encryptedFileName)).exists(),
        isFalse,
      );
      await reloadedSrv.stopAllVideoStreams();
    });

    test('detectDuplicateAssets matches by sourceAssetId and legacy metadata, and importAssets honors isCancelled', () async {
      await storageService.init();

      final fileA = File(p.join(sourceDir.path, 'IMG_0001.jpg'));
      final fileB = File(p.join(sourceDir.path, 'IMG_0002.jpg'));
      final fileBModified = File(p.join(sourceDir.path, 'IMG_0002_copy.jpg'));
      final fileC = File(p.join(sourceDir.path, 'IMG_0003.jpg'));

      await fileA.writeAsBytes(Uint8List.fromList(List<int>.generate(120, (i) => i)), flush: true);
      await fileB.writeAsBytes(Uint8List.fromList(List<int>.generate(240, (i) => i % 251)), flush: true);
      await fileBModified.writeAsBytes(Uint8List.fromList(List<int>.generate(300, (i) => i % 200)), flush: true);
      await fileC.writeAsBytes(Uint8List.fromList(List<int>.generate(180, (i) => i)), flush: true);

      // Item A: imported with sourceAssetId (v1.3.0+).
      await storageService.importFile(
        sourceFile: fileA,
        category: VaultCategory.pribadi,
        mediaType: VaultMediaType.image,
        originalName: 'IMG_0001.jpg',
        sourceAssetId: 'gallery-id-A',
        width: 800,
        height: 600,
      );

      // Item B: imported WITHOUT sourceAssetId (simulating legacy v1.0–v1.2 backup).
      await storageService.importFile(
        sourceFile: fileB,
        category: VaultCategory.pribadi,
        mediaType: VaultMediaType.image,
        originalName: 'IMG_0002.jpg',
        width: 1080,
        height: 1920,
      );

      final scan = await storageService.detectDuplicateAssets(<AssetEntity>[
        // Matches Item A via sourceAssetId.
        _FakeAssetEntity(
          id: 'gallery-id-A',
          typeInt: AssetType.image.index,
          width: 800,
          height: 600,
          title: 'renamed_A.jpg',
          originFile: fileA,
        ),
        // Matches legacy Item B via name + type + dimensions + byte size.
        _FakeAssetEntity(
          id: 'gallery-id-B',
          typeInt: AssetType.image.index,
          width: 1080,
          height: 1920,
          title: 'IMG_0002.jpg',
          originFile: fileB,
        ),
        // Same name as Item B, DIFFERENT byte size -> NOT a duplicate!
        _FakeAssetEntity(
          id: 'gallery-id-B-diff',
          typeInt: AssetType.image.index,
          width: 1080,
          height: 1920,
          title: 'IMG_0002.jpg',
          originFile: fileBModified,
        ),
        // Brand new file C.
        _FakeAssetEntity(
          id: 'gallery-id-C',
          typeInt: AssetType.image.index,
          width: 640,
          height: 480,
          title: 'IMG_0003.jpg',
          originFile: fileC,
        ),
      ]);

      expect(scan.hasDuplicates, isTrue);
      expect(scan.allDuplicates, isFalse);
      expect(scan.duplicateAssets.map((e) => e.id), <String>[
        'gallery-id-A',
        'gallery-id-B',
      ]);
      expect(scan.uniqueAssets.map((e) => e.id), <String>[
        'gallery-id-B-diff',
        'gallery-id-C',
      ]);

      // Verify isCancelled stops import gracefully after the first item.
      var importedSoFar = 0;
      final cancelRes = await storageService.importAssets(
        assets: scan.uniqueAssets,
        category: VaultCategory.other,
        onProgress: (done, _) => importedSoFar = done,
        isCancelled: () => importedSoFar >= 1,
      );
      expect(cancelRes.cancelled, isTrue);
      expect(cancelRes.importedItems, hasLength(1));
      expect(cancelRes.importedItems.single.sourceAssetId, 'gallery-id-B-diff');
    });
  });
}
