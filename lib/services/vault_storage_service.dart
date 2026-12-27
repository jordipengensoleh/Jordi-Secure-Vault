import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:uuid/uuid.dart';

import '../models/vault_item.dart';
import 'crypto_service.dart';
import 'local_video_server.dart';

typedef VaultDirectoryProvider = Future<Directory> Function();
typedef MediaExportHandler = Future<String> Function(
  VaultItem item,
  Stream<Uint8List> decryptedStream,
);
typedef OriginalAssetDeleter = Future<bool> Function(List<String> assetIds);

class VaultStorageService {
  static const String mediaExportChannelName =
      'com.kursconverter.app/media_export';
  static const int exportChunkSizeBytes = 256 * 1024; // 256 KB
  static const String _vaultDirName = 'vault';
  static const String _indexFileName = 'index.dat';
  static const String _nomediaFileName = '.nomedia';

  final CryptoService _cryptoService;
  final LocalVideoServer _localVideoServer;
  final VaultDirectoryProvider _baseDirectoryProvider;
  final MediaExportHandler? _exportHandler;
  final OriginalAssetDeleter? _originalAssetDeleter;
  final MethodChannel _exportChannel;
  final Uuid _uuid;

  Directory? _vaultDir;
  List<VaultItem> _items = <VaultItem>[];
  List<VaultAlbum> _albums = <VaultAlbum>[];
  bool _initialized = false;
  Future<void>? _initFuture;
  Future<void> _mutationQueue = Future<void>.value();

  VaultStorageService({
    required this._cryptoService,
    required this._localVideoServer,
    Directory? baseDirectory,
    VaultDirectoryProvider? baseDirectoryProvider,
    this._exportHandler,
    this._originalAssetDeleter,
    MethodChannel? exportChannel,
    Uuid? uuid,
  })  : _baseDirectoryProvider = baseDirectory != null
            ? (() async => baseDirectory)
            : (baseDirectoryProvider ?? getApplicationDocumentsDirectory),
        _exportChannel =
            exportChannel ?? const MethodChannel(mediaExportChannelName),
        _uuid = uuid ?? const Uuid();

  Future<void> init() {
    if (_initialized) {
      return Future<void>.value();
    }
    return _initFuture ??= _initializeInternal();
  }

  Future<void> _initializeInternal() async {
    try {
      await _cryptoService.ensureInitialized();
      final baseDir = await _baseDirectoryProvider();
      final vaultDir = Directory(p.join(baseDir.path, _vaultDirName));
      await vaultDir.create(recursive: true);
      await _ensureNomediaFile(vaultDir);

      for (final category in VaultCategory.values) {
        final categoryDir =
            Directory(p.join(vaultDir.path, category.folderName));
        await categoryDir.create(recursive: true);
        await _ensureNomediaFile(categoryDir);
      }

      _vaultDir = vaultDir;
      final loaded = await _loadEncryptedIndex(vaultDir);
      _items = loaded.items;
      _albums = loaded.albums;
      _initialized = true;
    } catch (_) {
      _initFuture = null;
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // Vault Items Queries
  // ---------------------------------------------------------------------------

  Future<List<VaultItem>> listItems(VaultCategory category) async {
    await init();
    final filtered =
        _items.where((item) => item.category == category).toList(growable: false)
          ..sort((a, b) => b.importedAt.compareTo(a.importedAt));
    return List<VaultItem>.unmodifiable(filtered);
  }

  Future<List<VaultItem>> listItemsInAlbum(String albumId) async {
    await init();
    final filtered =
        _items.where((item) => item.albumId == albumId).toList(growable: false)
          ..sort((a, b) => b.importedAt.compareTo(a.importedAt));
    return List<VaultItem>.unmodifiable(filtered);
  }

  Future<List<VaultItem>> listAllItems() async {
    await init();
    final copy = List<VaultItem>.from(_items)
      ..sort((a, b) => b.importedAt.compareTo(a.importedAt));
    return List<VaultItem>.unmodifiable(copy);
  }

  // ---------------------------------------------------------------------------
  // Custom Vault Albums CRUD (Stored Encrypted in index.dat)
  // ---------------------------------------------------------------------------

  Future<List<VaultAlbum>> listAlbums(VaultCategory category) async {
    await init();
    final filtered = _albums
        .where((album) => album.category == category)
        .toList(growable: false)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return List<VaultAlbum>.unmodifiable(filtered);
  }

  Future<List<VaultAlbum>> listAllAlbums() async {
    await init();
    final copy = List<VaultAlbum>.from(_albums)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return List<VaultAlbum>.unmodifiable(copy);
  }

  Future<VaultAlbum> createAlbum({
    required String name,
    required VaultCategory category,
    DateTime? createdAt,
  }) async {
    await init();
    final cleaned = name.trim();
    if (cleaned.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Album name cannot be empty.');
    }

    return _runSerializedMutation<VaultAlbum>(() async {
      final album = VaultAlbum(
        id: _uuid.v4(),
        name: cleaned,
        category: category,
        createdAt: (createdAt ?? DateTime.now()).toUtc(),
      );
      _albums.add(album);
      await _persistEncryptedIndex();
      return album;
    });
  }

  /// Finds an existing album in [category] matching [name] (case-insensitive)
  /// or creates a new one if none exists yet.
  Future<VaultAlbum> findOrCreateAlbum({
    required String name,
    required VaultCategory category,
  }) async {
    await init();
    final cleaned = name.trim();
    if (cleaned.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Album name cannot be empty.');
    }

    return _runSerializedMutation<VaultAlbum>(() async {
      final lower = cleaned.toLowerCase();
      for (final existing in _albums) {
        if (existing.category == category &&
            existing.name.trim().toLowerCase() == lower) {
          return existing;
        }
      }

      final album = VaultAlbum(
        id: _uuid.v4(),
        name: cleaned,
        category: category,
        createdAt: DateTime.now().toUtc(),
      );
      _albums.add(album);
      await _persistEncryptedIndex();
      return album;
    });
  }

  Future<VaultAlbum> renameAlbum(String albumId, String newName) async {
    await init();
    final cleaned = newName.trim();
    if (cleaned.isEmpty) {
      throw ArgumentError.value(
        newName,
        'newName',
        'Album name cannot be empty.',
      );
    }

    return _runSerializedMutation<VaultAlbum>(() async {
      final index = _albums.indexWhere((album) => album.id == albumId);
      if (index < 0) {
        throw StateError('Vault album not found: $albumId');
      }
      final updated = _albums[index].copyWith(name: cleaned);
      _albums[index] = updated;
      await _persistEncryptedIndex();
      return updated;
    });
  }

  /// Deletes a vault album.
  /// - When [deleteItems] is `false` (default), encrypted media stay safely
  ///   in the parent tab (`albumId` cleared to `null`).
  /// - When [deleteItems] is `true`, all items inside the album are permanently
  ///   deleted from disk as well.
  Future<void> deleteAlbum(
    String albumId, {
    bool deleteItems = false,
  }) async {
    await init();
    await _runSerializedMutation<void>(() async {
      _albums.removeWhere((album) => album.id == albumId);

      if (deleteItems) {
        final targets = _items
            .where((item) => item.albumId == albumId)
            .toList(growable: false);
        for (final target in targets) {
          await _safeDelete(_mediaFile(target.category, target.encryptedFileName));
          if (target.encryptedThumbName != null) {
            await _safeDelete(
              _mediaFile(target.category, target.encryptedThumbName!),
            );
          }
        }
        _items.removeWhere((item) => item.albumId == albumId);
      } else {
        for (var i = 0; i < _items.length; i++) {
          if (_items[i].albumId == albumId) {
            _items[i] = _items[i].copyWith(albumId: null);
          }
        }
      }

      await _persistEncryptedIndex();
    });
  }

  Future<VaultItem> moveItemToAlbum(VaultItem item, String? albumId) async {
    await init();
    return _runSerializedMutation<VaultItem>(() async {
      final index = _items.indexWhere((element) => element.id == item.id);
      if (index < 0) {
        throw StateError('Vault item not found: ${item.id}');
      }

      var current = _items[index];
      if (albumId == null) {
        if (current.albumId == null) {
          return current;
        }
        final updated = current.copyWith(albumId: null);
        _items[index] = updated;
        await _persistEncryptedIndex();
        return updated;
      }

      VaultAlbum? targetAlbum;
      for (final album in _albums) {
        if (album.id == albumId) {
          targetAlbum = album;
          break;
        }
      }
      if (targetAlbum == null) {
        throw StateError('Vault album not found: $albumId');
      }

      if (current.category != targetAlbum.category) {
        current = await _moveEncryptedFilesBetweenCategories(
          current,
          targetAlbum.category,
        );
      }

      final updated = current.copyWith(
        category: targetAlbum.category,
        albumId: targetAlbum.id,
      );
      _items[index] = updated;
      await _persistEncryptedIndex();
      return updated;
    });
  }

  // ---------------------------------------------------------------------------
  // Import / Export / Media Operations
  // ---------------------------------------------------------------------------

  Future<ImportResult> importAssets({
    required List<AssetEntity> assets,
    required VaultCategory category,
    String? albumId,
    void Function(int done, int total)? onProgress,
  }) async {
    await init();

    final importedItems = <VaultItem>[];
    final sourceAssetIds = <String>[];
    var failedCount = 0;
    final total = assets.length;

    for (var i = 0; i < total; i++) {
      final asset = assets[i];
      try {
        if (asset.type != AssetType.image && asset.type != AssetType.video) {
          failedCount++;
          continue;
        }

        final mediaType = asset.type == AssetType.video
            ? VaultMediaType.video
            : VaultMediaType.image;

        final originFile = await asset.originFile;
        if (originFile == null || !await originFile.exists()) {
          failedCount++;
          continue;
        }

        final originalName = await _resolveAssetName(asset, originFile, mediaType);
        final mimeType = _resolveMimeType(
          explicitMime: asset.mimeType,
          fileName: originalName,
          fallbackPath: originFile.path,
          mediaType: mediaType,
        );

        Uint8List? thumbBytes;
        try {
          thumbBytes = await asset.thumbnailDataWithSize(
            const ThumbnailSize.square(320),
            quality: 80,
          );
        } catch (_) {
          thumbBytes = null;
        }

        final width = asset.orientatedWidth > 0
            ? asset.orientatedWidth
            : asset.width;
        final height = asset.orientatedHeight > 0
            ? asset.orientatedHeight
            : asset.height;
        final durationMs =
            mediaType == VaultMediaType.video ? asset.duration * 1000 : 0;

        final vaultItem = await importFile(
          sourceFile: originFile,
          category: category,
          mediaType: mediaType,
          albumId: albumId,
          originalName: originalName,
          mimeType: mimeType,
          thumbnailBytes: thumbBytes,
          width: width,
          height: height,
          durationMs: durationMs,
        );

        importedItems.add(vaultItem);
        sourceAssetIds.add(asset.id);
      } catch (_) {
        failedCount++;
      } finally {
        onProgress?.call(i + 1, total);
      }
    }

    return ImportResult(
      importedItems: List<VaultItem>.unmodifiable(importedItems),
      sourceAssetIds: List<String>.unmodifiable(sourceAssetIds),
      failedCount: failedCount,
    );
  }

  /// Encrypts and registers a local file directly into the vault.
  /// Used internally by [importAssets] and directly by automated tests.
  Future<VaultItem> importFile({
    required File sourceFile,
    required VaultCategory category,
    required VaultMediaType mediaType,
    String? albumId,
    String? originalName,
    String? mimeType,
    Uint8List? thumbnailBytes,
    int width = 0,
    int height = 0,
    int durationMs = 0,
    DateTime? importedAt,
  }) async {
    await init();

    if (!await sourceFile.exists()) {
      throw FileSystemException('Source file does not exist', sourceFile.path);
    }

    final id = _uuid.v4();
    final encryptedFileName = '$id.dat';
    final categoryDir = _categoryDirectory(category);
    final destFile = File(p.join(categoryDir.path, encryptedFileName));

    String? encryptedThumbName;
    String? thumbIvBase64;
    File? destThumbFile;

    try {
      final encryptedMeta =
          await _cryptoService.encryptFileStreaming(sourceFile, destFile);

      if (thumbnailBytes != null && thumbnailBytes.isNotEmpty) {
        encryptedThumbName = '$id.thumb.dat';
        destThumbFile = File(p.join(categoryDir.path, encryptedThumbName));
        final thumbMeta = await _cryptoService.encryptBytesToFile(
          thumbnailBytes,
          destThumbFile,
        );
        thumbIvBase64 = thumbMeta.ivBase64;
      }

      final resolvedName = (originalName != null && originalName.trim().isNotEmpty)
          ? originalName.trim()
          : p.basename(sourceFile.path);
      final resolvedMime = _resolveMimeType(
        explicitMime: mimeType,
        fileName: resolvedName,
        fallbackPath: sourceFile.path,
        mediaType: mediaType,
      );

      final item = VaultItem(
        id: id,
        originalName: resolvedName,
        mimeType: resolvedMime,
        encryptedFileName: encryptedFileName,
        ivBase64: encryptedMeta.ivBase64,
        encryptedThumbName: encryptedThumbName,
        thumbIvBase64: thumbIvBase64,
        mediaType: mediaType,
        category: category,
        albumId: albumId,
        originalSizeBytes: encryptedMeta.originalSize,
        encryptedSizeBytes: encryptedMeta.encryptedSize,
        width: width,
        height: height,
        durationMs: durationMs,
        importedAt: (importedAt ?? DateTime.now()).toUtc(),
      );

      await _runSerializedMutation(() async {
        _items.add(item);
        await _persistEncryptedIndex();
      });

      return item;
    } catch (_) {
      await _safeDelete(destFile);
      await _safeDelete(destThumbFile);
      rethrow;
    }
  }

  Future<bool> deleteOriginalAssets(List<String> assetIds) async {
    if (assetIds.isEmpty) {
      return true;
    }
    final customDeleter = _originalAssetDeleter;
    if (customDeleter != null) {
      try {
        return await customDeleter(assetIds);
      } catch (_) {
        return false;
      }
    }
    try {
      final deletedIds = await PhotoManager.editor.deleteWithIds(assetIds);
      return deletedIds.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<Uint8List?> readThumbnailBytes(VaultItem item) async {
    await init();
    final current = _findItemById(item.id) ?? item;
    final thumbName = current.encryptedThumbName;
    final thumbIv = current.thumbIvBase64;
    if (thumbName == null || thumbIv == null) {
      return null;
    }

    final thumbFile = _mediaFile(current.category, thumbName);
    if (!await thumbFile.exists()) {
      return null;
    }
    return _cryptoService.decryptFileToBytes(thumbFile, thumbIv);
  }

  Future<Uint8List> readImageBytes(VaultItem item) async {
    await init();
    final current = _findItemById(item.id) ?? item;
    final file = _mediaFile(current.category, current.encryptedFileName);
    if (!await file.exists()) {
      throw FileSystemException('Encrypted media file not found', file.path);
    }
    return _cryptoService.decryptFileToBytes(file, current.ivBase64);
  }

  Future<Uri> openVideoStreamUrl(VaultItem item) async {
    await init();
    final current = _findItemById(item.id) ?? item;
    final file = _mediaFile(current.category, current.encryptedFileName);
    if (!await file.exists()) {
      throw FileSystemException('Encrypted video file not found', file.path);
    }
    return _localVideoServer.registerStream(
      encryptedFile: file,
      ivBase64: current.ivBase64,
      originalSizeBytes: current.originalSizeBytes,
      mimeType: current.mimeType,
    );
  }

  void closeVideoStreamUrl(Uri streamUrl) {
    _localVideoServer.revokeStream(streamUrl);
  }

  Future<void> stopAllVideoStreams() async {
    await _localVideoServer.stopAll();
  }

  Future<VaultItem> moveItem(VaultItem item, VaultCategory targetCategory) async {
    await init();
    return _runSerializedMutation<VaultItem>(() async {
      final index = _items.indexWhere((element) => element.id == item.id);
      if (index < 0) {
        throw StateError('Vault item not found: ${item.id}');
      }

      final current = _items[index];
      if (current.category == targetCategory) {
        return current;
      }

      final moved = await _moveEncryptedFilesBetweenCategories(
        current,
        targetCategory,
      );
      final updated = moved.copyWith(category: targetCategory, albumId: null);
      _items[index] = updated;
      await _persistEncryptedIndex();
      return updated;
    });
  }

  Future<VaultItem> _moveEncryptedFilesBetweenCategories(
    VaultItem current,
    VaultCategory targetCategory,
  ) async {
    final srcMain = _mediaFile(current.category, current.encryptedFileName);
    final dstMain = _mediaFile(targetCategory, current.encryptedFileName);
    if (!await srcMain.exists()) {
      throw FileSystemException(
        'Source encrypted vault file not found',
        srcMain.path,
      );
    }

    await _moveFile(srcMain, dstMain);

    final thumbName = current.encryptedThumbName;
    if (thumbName != null) {
      final srcThumb = _mediaFile(current.category, thumbName);
      final dstThumb = _mediaFile(targetCategory, thumbName);
      if (await srcThumb.exists()) {
        try {
          await _moveFile(srcThumb, dstThumb);
        } catch (_) {
          // Roll back the main file move if thumbnail move fails.
          try {
            await _moveFile(dstMain, srcMain);
          } catch (_) {}
          rethrow;
        }
      }
    }
    return current;
  }

  Future<void> deleteItemPermanently(VaultItem item) async {
    await init();
    await _runSerializedMutation<void>(() async {
      final index = _items.indexWhere((element) => element.id == item.id);
      final target = index >= 0 ? _items[index] : item;

      final mainFile = _mediaFile(target.category, target.encryptedFileName);
      await _safeDelete(mainFile);

      final thumbName = target.encryptedThumbName;
      if (thumbName != null) {
        final thumbFile = _mediaFile(target.category, thumbName);
        await _safeDelete(thumbFile);
      }

      if (index >= 0) {
        _items.removeAt(index);
        await _persistEncryptedIndex();
      }
    });
  }

  Future<String> exportItemToGallery(VaultItem item) async {
    await init();
    final current = _findItemById(item.id) ?? item;
    final encryptedFile =
        _mediaFile(current.category, current.encryptedFileName);
    if (!await encryptedFile.exists()) {
      throw FileSystemException(
        'Encrypted vault file not found for export',
        encryptedFile.path,
      );
    }

    final decryptedStream = _cryptoService.decryptFileStream(
      encryptedFile,
      current.ivBase64,
      chunkSize: exportChunkSizeBytes,
    );

    final customHandler = _exportHandler;
    if (customHandler != null) {
      return customHandler(current, decryptedStream);
    }

    final sessionId = await _exportChannel.invokeMethod<String>(
      'beginExport',
      <String, dynamic>{
        'displayName': current.originalName,
        'mimeType': current.mimeType,
        'isVideo': current.mediaType == VaultMediaType.video,
      },
    );

    if (sessionId == null || sessionId.isEmpty) {
      throw StateError('Native media export failed to return a sessionId.');
    }

    try {
      await for (final chunk in decryptedStream) {
        if (chunk.isEmpty) {
          continue;
        }
        await _exportChannel.invokeMethod<bool>(
          'writeExportChunk',
          <String, dynamic>{
            'sessionId': sessionId,
            'bytes': chunk,
          },
        );
      }

      final exportedLocation = await _exportChannel.invokeMethod<String>(
        'finishExport',
        <String, dynamic>{
          'sessionId': sessionId,
        },
      );
      return exportedLocation ?? '';
    } catch (_) {
      try {
        await _exportChannel.invokeMethod<bool>(
          'abortExport',
          <String, dynamic>{
            'sessionId': sessionId,
          },
        );
      } catch (_) {
        // Ignore abort cleanup error and rethrow the original failure.
      }
      rethrow;
    }
  }

  Future<VaultStorageStats> getStorageStats() async {
    await init();
    var pribadiBytes = 0;
    var otherBytes = 0;
    var pribadiItems = 0;
    var otherItems = 0;
    var imageCount = 0;
    var videoCount = 0;

    for (final item in List<VaultItem>.from(_items)) {
      var itemDiskBytes = 0;
      final mainFile = _mediaFile(item.category, item.encryptedFileName);
      if (await mainFile.exists()) {
        itemDiskBytes += await mainFile.length();
      } else {
        itemDiskBytes += item.encryptedSizeBytes;
      }

      final thumbName = item.encryptedThumbName;
      if (thumbName != null) {
        final thumbFile = _mediaFile(item.category, thumbName);
        if (await thumbFile.exists()) {
          itemDiskBytes += await thumbFile.length();
        }
      }

      if (item.category == VaultCategory.pribadi) {
        pribadiItems++;
        pribadiBytes += itemDiskBytes;
      } else {
        otherItems++;
        otherBytes += itemDiskBytes;
      }

      if (item.mediaType == VaultMediaType.video) {
        videoCount++;
      } else {
        imageCount++;
      }
    }

    return VaultStorageStats(
      totalBytes: pribadiBytes + otherBytes,
      pribadiBytes: pribadiBytes,
      otherBytes: otherBytes,
      totalItems: pribadiItems + otherItems,
      pribadiItems: pribadiItems,
      otherItems: otherItems,
      imageCount: imageCount,
      videoCount: videoCount,
    );
  }

  VaultItem? _findItemById(String id) {
    for (final item in _items) {
      if (item.id == id) {
        return item;
      }
    }
    return null;
  }

  Directory get _requireVaultDir {
    final dir = _vaultDir;
    if (dir == null) {
      throw StateError('VaultStorageService has not been initialized.');
    }
    return dir;
  }

  Directory _categoryDirectory(VaultCategory category) {
    return Directory(p.join(_requireVaultDir.path, category.folderName));
  }

  File _mediaFile(VaultCategory category, String fileName) {
    return File(p.join(_categoryDirectory(category).path, fileName));
  }

  File _indexFile(Directory vaultDir) {
    return File(p.join(vaultDir.path, _indexFileName));
  }

  Future<void> _ensureNomediaFile(Directory dir) async {
    final nomedia = File(p.join(dir.path, _nomediaFileName));
    if (!await nomedia.exists()) {
      await nomedia.create(recursive: true);
    }
  }

  Future<({List<VaultItem> items, List<VaultAlbum> albums})>
      _loadEncryptedIndex(Directory vaultDir) async {
    final indexFile = _indexFile(vaultDir);
    if (!await indexFile.exists()) {
      return (items: <VaultItem>[], albums: <VaultAlbum>[]);
    }

    final rawEncrypted = await indexFile.readAsBytes();
    if (rawEncrypted.isEmpty) {
      return (items: <VaultItem>[], albums: <VaultAlbum>[]);
    }

    final plainBytes =
        await _cryptoService.decryptBytesWithIvPrefix(rawEncrypted);
    final decoded = jsonDecode(utf8.decode(plainBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Vault index JSON root must be an object.');
    }

    final rawItems = decoded['items'];
    final items = rawItems is List<dynamic>
        ? rawItems
            .map(
              (dynamic entry) =>
                  VaultItem.fromJson(Map<String, dynamic>.from(entry as Map)),
            )
            .toList(growable: true)
        : <VaultItem>[];

    final rawAlbums = decoded['albums'];
    final albums = rawAlbums is List<dynamic>
        ? rawAlbums
            .map(
              (dynamic entry) =>
                  VaultAlbum.fromJson(Map<String, dynamic>.from(entry as Map)),
            )
            .toList(growable: true)
        : <VaultAlbum>[];

    return (items: items, albums: albums);
  }

  Future<void> _persistEncryptedIndex() async {
    final vaultDir = _requireVaultDir;
    final payload = <String, dynamic>{
      'version': 2,
      'albums': _albums.map((album) => album.toJson()).toList(growable: false),
      'items': _items.map((item) => item.toJson()).toList(growable: false),
    };
    final plainBytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    final encryptedBytes =
        await _cryptoService.encryptBytesWithIvPrefix(plainBytes);

    final indexFile = _indexFile(vaultDir);
    final tempFile = File('${indexFile.path}.${_uuid.v4()}.tmp');
    try {
      await tempFile.writeAsBytes(encryptedBytes, flush: true);
      await tempFile.rename(indexFile.path);
    } catch (_) {
      await _safeDelete(tempFile);
      rethrow;
    }
  }

  Future<T> _runSerializedMutation<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _mutationQueue = _mutationQueue.then((_) async {
      try {
        final result = await action();
        completer.complete(result);
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<void> _moveFile(File source, File destination) async {
    await destination.parent.create(recursive: true);
    try {
      await source.rename(destination.path);
    } on FileSystemException {
      await source.copy(destination.path);
      await source.delete();
    }
  }

  Future<void> _safeDelete(File? file) async {
    if (file == null) return;
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore cleanup errors.
    }
  }

  Future<String> _resolveAssetName(
    AssetEntity asset,
    File originFile,
    VaultMediaType mediaType,
  ) async {
    final directTitle = asset.title?.trim();
    if (directTitle != null && directTitle.isNotEmpty) {
      return directTitle;
    }
    try {
      final asyncTitle = (await asset.titleAsync).trim();
      if (asyncTitle.isNotEmpty) {
        return asyncTitle;
      }
    } catch (_) {
      // Fall back to file basename.
    }

    final fileBase = p.basename(originFile.path).trim();
    if (fileBase.isNotEmpty) {
      return fileBase;
    }

    final ext = mediaType == VaultMediaType.video ? 'mp4' : 'jpg';
    return 'media_${DateTime.now().millisecondsSinceEpoch}.$ext';
  }

  String _resolveMimeType({
    required String? explicitMime,
    required String fileName,
    required String fallbackPath,
    required VaultMediaType mediaType,
  }) {
    if (explicitMime != null && explicitMime.trim().isNotEmpty) {
      return explicitMime.trim();
    }

    var ext = p.extension(fileName).toLowerCase();
    if (ext.isEmpty) {
      ext = p.extension(fallbackPath).toLowerCase();
    }

    switch (ext) {
      case '.jpg':
      case '.jpeg':
        return 'image/jpeg';
      case '.png':
        return 'image/png';
      case '.webp':
        return 'image/webp';
      case '.gif':
        return 'image/gif';
      case '.heic':
      case '.heif':
        return 'image/heic';
      case '.bmp':
        return 'image/bmp';
      case '.mp4':
      case '.m4v':
        return 'video/mp4';
      case '.mov':
        return 'video/quicktime';
      case '.mkv':
        return 'video/x-matroska';
      case '.webm':
        return 'video/webm';
      case '.3gp':
        return 'video/3gpp';
      case '.avi':
        return 'video/x-msvideo';
      default:
        return mediaType == VaultMediaType.video ? 'video/mp4' : 'image/jpeg';
    }
  }
}
