import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/vault_file_item.dart';
import 'crypto_service.dart';

abstract class FileVaultPlatformAdapter {
  Future<List<PickedExternalFile>> pickDocuments();
  Future<PickedExternalFolder?> pickFolder();
  Future<({String tempPath, int sizeBytes})?> copyContentUriToTemp(String uri);
  Future<bool> deleteDocumentUri(String uri);
  Future<String> exportEncryptedStream({
    required String displayName,
    required String mimeType,
    required String subFolder,
    required Stream<Uint8List> decryptedStream,
  });
  Future<int> getPdfPageCount(String pdfPath);
  Future<Uint8List?> renderPdfPage({
    required String pdfPath,
    required int pageIndex,
    int widthPx = 1200,
  });
}

class MethodChannelFileVaultAdapter implements FileVaultPlatformAdapter {
  static const String channelName = 'com.kursconverter.app/file_vault';
  static const MethodChannel _channel = MethodChannel(channelName);

  const MethodChannelFileVaultAdapter();

  @override
  Future<List<PickedExternalFile>> pickDocuments() async {
    try {
      final rawList = await _channel.invokeMethod<List<Object?>>(
        'pickDocuments',
      );
      if (rawList == null) return const <PickedExternalFile>[];
      final result = <PickedExternalFile>[];
      for (final item in rawList) {
        if (item is Map<Object?, Object?>) {
          result.add(PickedExternalFile.fromPlatformMap(item));
        }
      }
      return result;
    } on MissingPluginException {
      return const <PickedExternalFile>[];
    }
  }

  @override
  Future<PickedExternalFolder?> pickFolder() async {
    try {
      final map = await _channel.invokeMethod<Map<Object?, Object?>>(
        'pickFolder',
      );
      if (map == null) return null;
      return PickedExternalFolder.fromPlatformMap(map);
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<({String tempPath, int sizeBytes})?> copyContentUriToTemp(
    String uri,
  ) async {
    try {
      final map = await _channel.invokeMethod<Map<Object?, Object?>>(
        'copyContentUriToTemp',
        <String, Object?>{'uri': uri},
      );
      if (map == null) return null;
      final path = map['tempPath'] as String?;
      if (path == null || path.isEmpty) return null;
      return (
        tempPath: path,
        sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      );
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<bool> deleteDocumentUri(String uri) async {
    if (uri.isEmpty) return false;
    try {
      final deleted = await _channel.invokeMethod<bool>(
        'deleteDocumentUri',
        <String, Object?>{'uri': uri},
      );
      return deleted == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<String> exportEncryptedStream({
    required String displayName,
    required String mimeType,
    required String subFolder,
    required Stream<Uint8List> decryptedStream,
  }) async {
    final sessionId = await _channel.invokeMethod<String>(
      'beginFileExport',
      <String, Object?>{
        'displayName': displayName,
        'mimeType': mimeType,
        'subFolder': subFolder,
      },
    );
    if (sessionId == null || sessionId.isEmpty) {
      throw StateError('Failed to start document/folder export session.');
    }

    try {
      await for (final chunk in decryptedStream) {
        if (chunk.isEmpty) continue;
        await _channel.invokeMethod<bool>(
          'writeFileExportChunk',
          <String, Object?>{
            'sessionId': sessionId,
            'bytes': chunk,
          },
        );
      }
      final location = await _channel.invokeMethod<String>(
        'finishFileExport',
        <String, Object?>{'sessionId': sessionId},
      );
      return location ?? 'Documents/Restored';
    } catch (_) {
      try {
        await _channel.invokeMethod<bool>(
          'abortFileExport',
          <String, Object?>{'sessionId': sessionId},
        );
      } catch (_) {}
      rethrow;
    }
  }

  @override
  Future<int> getPdfPageCount(String pdfPath) async {
    try {
      final count = await _channel.invokeMethod<int>(
        'getPdfPageCount',
        <String, Object?>{'pdfPath': pdfPath},
      );
      return count ?? 0;
    } on MissingPluginException {
      return 0;
    }
  }

  @override
  Future<Uint8List?> renderPdfPage({
    required String pdfPath,
    required int pageIndex,
    int widthPx = 1200,
  }) async {
    try {
      return await _channel.invokeMethod<Uint8List>(
        'renderPdfPage',
        <String, Object?>{
          'pdfPath': pdfPath,
          'pageIndex': pageIndex,
          'widthPx': widthPx,
        },
      );
    } on MissingPluginException {
      return null;
    }
  }
}

/// In-memory fake adapter for unit and widget testing of Documents & Folders.
class FakeFileVaultPlatformAdapter implements FileVaultPlatformAdapter {
  List<PickedExternalFile> nextPickedDocuments;
  PickedExternalFolder? nextPickedFolder;
  final List<String> deletedUris = <String>[];
  final List<({String displayName, String subFolder, Uint8List bytes})>
      exportedFiles =
      <({String displayName, String subFolder, Uint8List bytes})>[];
  int fakePdfPageCount;
  Uint8List? fakePdfPagePng;

  FakeFileVaultPlatformAdapter({
    List<PickedExternalFile>? nextPickedDocuments,
    this.nextPickedFolder,
    this.fakePdfPageCount = 0,
    this.fakePdfPagePng,
  }) : nextPickedDocuments = List<PickedExternalFile>.from(
          nextPickedDocuments ?? const <PickedExternalFile>[],
        );

  @override
  Future<List<PickedExternalFile>> pickDocuments() async =>
      List<PickedExternalFile>.from(nextPickedDocuments);

  @override
  Future<PickedExternalFolder?> pickFolder() async => nextPickedFolder;

  @override
  Future<({String tempPath, int sizeBytes})?> copyContentUriToTemp(
    String uri,
  ) async {
    final all = <PickedExternalFile>[
      ...nextPickedDocuments,
      if (nextPickedFolder != null) ...nextPickedFolder!.files,
    ];
    for (final file in all) {
      if (file.uri == uri && file.tempPath != null) {
        return (tempPath: file.tempPath!, sizeBytes: file.sizeBytes);
      }
    }
    return null;
  }

  @override
  Future<bool> deleteDocumentUri(String uri) async {
    deletedUris.add(uri);
    return true;
  }

  @override
  Future<String> exportEncryptedStream({
    required String displayName,
    required String mimeType,
    required String subFolder,
    required Stream<Uint8List> decryptedStream,
  }) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in decryptedStream) {
      builder.add(chunk);
    }
    exportedFiles.add((
      displayName: displayName,
      subFolder: subFolder,
      bytes: builder.takeBytes(),
    ));
    return subFolder.isEmpty
        ? 'Documents/Restored/$displayName'
        : 'Documents/Restored/$subFolder/$displayName';
  }

  @override
  Future<int> getPdfPageCount(String pdfPath) async => fakePdfPageCount;

  @override
  Future<Uint8List?> renderPdfPage({
    required String pdfPath,
    required int pageIndex,
    int widthPx = 1200,
  }) async => fakePdfPagePng;
}

/// Encrypted Documents & Private Folders storage service backed by AES-256-CTR.
///
/// Stores encrypted payloads inside `<appDocs>/vault/documents/` and
/// `<appDocs>/vault/folders/` with `.nomedia` isolation and an encrypted
/// `vault/files_index.dat` metadata index.
class FileVaultService extends ChangeNotifier {
  static const String _vaultDirName = 'vault';
  static const String _documentsDirName = 'documents';
  static const String _foldersDirName = 'folders';
  static const String _indexFileName = 'files_index.dat';
  static const String _previewCacheDirName = 'secure_preview';
  static const String _nomediaFileName = '.nomedia';
  static const int exportChunkSizeBytes = 256 * 1024;

  final CryptoService cryptoService;
  final Directory? baseDirectory;
  final FileVaultPlatformAdapter platform;
  final Uuid _uuid;

  Directory? _vaultDir;
  List<VaultFileItem> _files = <VaultFileItem>[];
  List<VaultFolder> _folders = <VaultFolder>[];
  bool _initialized = false;
  Future<void>? _initFuture;
  Future<void>? _mutationQueue;

  FileVaultService({
    required this.cryptoService,
    this.baseDirectory,
    FileVaultPlatformAdapter? platform,
    Uuid? uuid,
  })  : platform = platform ?? const MethodChannelFileVaultAdapter(),
        _uuid = uuid ?? const Uuid();

  bool get isInitialized => _initialized;

  Future<void> init() {
    if (_initialized) return Future<void>.value();
    return _initFuture ??= _initializeInternal();
  }

  Future<void> _initializeInternal() async {
    try {
      await cryptoService.ensureInitialized();
      final base = baseDirectory ?? await getApplicationDocumentsDirectory();
      final vaultDir = Directory(p.join(base.path, _vaultDirName));
      await vaultDir.create(recursive: true);
      await _ensureNomedia(vaultDir);

      final docsDir = Directory(p.join(vaultDir.path, _documentsDirName));
      await docsDir.create(recursive: true);
      await _ensureNomedia(docsDir);

      final foldersDir = Directory(p.join(vaultDir.path, _foldersDirName));
      await foldersDir.create(recursive: true);
      await _ensureNomedia(foldersDir);

      _vaultDir = vaultDir;
      final loaded = await _loadEncryptedIndex(vaultDir);
      _files = loaded.files;
      _folders = loaded.folders;
      _initialized = true;
      await cleanupPreviewCache();
    } catch (_) {
      _initFuture = null;
      rethrow;
    }
  }

  // ---------------------------------------------------------------------------
  // Queries
  // ---------------------------------------------------------------------------

  Future<List<VaultFileItem>> listDocuments() async {
    await init();
    return List<VaultFileItem>.unmodifiable(
      _files.where((f) => f.folderId == null),
    );
  }

  Future<List<VaultFolder>> listFolders() async {
    await init();
    return List<VaultFolder>.unmodifiable(_folders);
  }

  Future<List<VaultFileItem>> listFilesInFolder(String folderId) async {
    await init();
    return List<VaultFileItem>.unmodifiable(
      _files.where((f) => f.folderId == folderId),
    );
  }

  Future<List<VaultFileItem>> listAllFiles() async {
    await init();
    return List<VaultFileItem>.unmodifiable(_files);
  }

  Future<FileVaultStorageStats> getStorageStats() async {
    await init();
    var docsCount = 0;
    var docsBytes = 0;
    var folderFilesCount = 0;
    var folderFilesBytes = 0;

    for (final item in List<VaultFileItem>.from(_files)) {
      final file = _encryptedFileFor(item);
      final bytes = await file.exists()
          ? await file.length()
          : item.encryptedSizeBytes;
      if (item.folderId == null) {
        docsCount++;
        docsBytes += bytes;
      } else {
        folderFilesCount++;
        folderFilesBytes += bytes;
      }
    }

    return FileVaultStorageStats(
      documentsCount: docsCount,
      documentsBytes: docsBytes,
      foldersCount: _folders.length,
      folderFilesCount: folderFilesCount,
      folderFilesBytes: folderFilesBytes,
    );
  }

  Future<Map<String, ({int count, int bytes})>> getFolderMetrics() async {
    await init();
    final counts = <String, int>{};
    final bytes = <String, int>{};
    for (final folder in _folders) {
      counts[folder.id] = 0;
      bytes[folder.id] = 0;
    }
    for (final file in _files) {
      final fid = file.folderId;
      if (fid != null && counts.containsKey(fid)) {
        counts[fid] = (counts[fid] ?? 0) + 1;
        bytes[fid] = (bytes[fid] ?? 0) + file.originalSizeBytes;
      }
    }
    return <String, ({int count, int bytes})>{
      for (final folder in _folders)
        folder.id: (count: counts[folder.id] ?? 0, bytes: bytes[folder.id] ?? 0),
    };
  }

  // ---------------------------------------------------------------------------
  // Folder CRUD
  // ---------------------------------------------------------------------------

  Future<VaultFolder> createFolder({
    required String name,
    String? sourceTreeUri,
    DateTime? createdAt,
  }) async {
    await init();
    final cleaned = name.trim();
    if (cleaned.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Folder name cannot be empty.');
    }

    final folder = await _runSerializedMutation<VaultFolder>(() async {
      final created = VaultFolder(
        id: _uuid.v4(),
        name: cleaned,
        sourceTreeUri: sourceTreeUri,
        createdAt: (createdAt ?? DateTime.now()).toUtc(),
      );
      _folders.add(created);
      await _persistEncryptedIndex();
      return created;
    });
    notifyListeners();
    return folder;
  }

  Future<VaultFolder> findOrCreateFolder({
    required String name,
    String? sourceTreeUri,
  }) async {
    await init();
    final cleaned = name.trim();
    if (cleaned.isEmpty) {
      throw ArgumentError.value(name, 'name', 'Folder name cannot be empty.');
    }

    final folder = await _runSerializedMutation<VaultFolder>(() async {
      final lower = cleaned.toLowerCase();
      for (final existing in _folders) {
        if (existing.name.trim().toLowerCase() == lower) {
          return existing;
        }
      }
      final created = VaultFolder(
        id: _uuid.v4(),
        name: cleaned,
        sourceTreeUri: sourceTreeUri,
        createdAt: DateTime.now().toUtc(),
      );
      _folders.add(created);
      await _persistEncryptedIndex();
      return created;
    });
    notifyListeners();
    return folder;
  }

  Future<VaultFolder> renameFolder(String folderId, String newName) async {
    await init();
    final cleaned = newName.trim();
    if (cleaned.isEmpty) {
      throw ArgumentError.value(newName, 'newName', 'Name cannot be empty.');
    }

    final updated = await _runSerializedMutation<VaultFolder>(() async {
      final idx = _folders.indexWhere((f) => f.id == folderId);
      if (idx < 0) throw StateError('Folder not found: $folderId');
      final renamed = _folders[idx].copyWith(name: cleaned);
      _folders[idx] = renamed;
      await _persistEncryptedIndex();
      return renamed;
    });
    notifyListeners();
    return updated;
  }

  Future<void> deleteFolder(String folderId) async {
    await init();
    await _runSerializedMutation<void>(() async {
      _folders.removeWhere((f) => f.id == folderId);
      final targets =
          _files.where((f) => f.folderId == folderId).toList(growable: false);
      for (final item in targets) {
        await _safeDelete(_encryptedFileFor(item));
      }
      _files.removeWhere((f) => f.folderId == folderId);
      await _persistEncryptedIndex();
    });
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Duplicate Detection & Encrypted Import / Export / Preview
  // ---------------------------------------------------------------------------

  Future<FileDuplicateScanResult> detectDuplicateFiles(
    List<PickedExternalFile> candidates, {
    String? folderId,
  }) async {
    await init();
    final scope = _files.where((f) => f.folderId == folderId).toList();
    if (candidates.isEmpty || scope.isEmpty) {
      return FileDuplicateScanResult(
        uniqueFiles: List<PickedExternalFile>.unmodifiable(candidates),
        duplicateFiles: const <PickedExternalFile>[],
      );
    }

    final existingUris = <String>{
      for (final f in scope)
        if (f.sourceUri != null && f.sourceUri!.isNotEmpty) f.sourceUri!,
    };
    final byLowerName = <String, List<VaultFileItem>>{};
    for (final f in scope) {
      byLowerName
          .putIfAbsent(f.originalName.trim().toLowerCase(), () => [])
          .add(f);
    }

    final unique = <PickedExternalFile>[];
    final duplicates = <PickedExternalFile>[];

    for (final candidate in candidates) {
      if (candidate.uri.isNotEmpty && existingUris.contains(candidate.uri)) {
        duplicates.add(candidate);
        continue;
      }

      final matches = byLowerName[candidate.displayName.trim().toLowerCase()];
      var isDup = false;
      if (matches != null) {
        for (final existing in matches) {
          if (candidate.sizeBytes > 0 &&
              existing.originalSizeBytes > 0 &&
              candidate.sizeBytes == existing.originalSizeBytes) {
            isDup = true;
            break;
          }
          if (candidate.sizeBytes == 0 &&
              candidate.relativePath == existing.relativePath) {
            isDup = true;
            break;
          }
        }
      }

      if (isDup) {
        duplicates.add(candidate);
      } else {
        unique.add(candidate);
      }
    }

    return FileDuplicateScanResult(
      uniqueFiles: List<PickedExternalFile>.unmodifiable(unique),
      duplicateFiles: List<PickedExternalFile>.unmodifiable(duplicates),
    );
  }

  Future<VaultFileItem> importLocalFile({
    required File sourceFile,
    String? originalName,
    String? mimeType,
    String? folderId,
    String? relativePath,
    String? sourceUri,
    DateTime? importedAt,
  }) async {
    await init();
    if (!await sourceFile.exists()) {
      throw FileSystemException('Source file not found', sourceFile.path);
    }

    final id = _uuid.v4();
    final encryptedFileName = '$id.dat';
    final targetDir = folderId == null ? _documentsDir : _foldersDir;
    final destFile = File(p.join(targetDir.path, encryptedFileName));

    try {
      final meta = await cryptoService.encryptFileStreaming(
        sourceFile,
        destFile,
      );
      final resolvedName =
          (originalName != null && originalName.trim().isNotEmpty)
              ? originalName.trim()
              : p.basename(sourceFile.path);
      final resolvedMime =
          (mimeType != null && mimeType.trim().isNotEmpty)
              ? mimeType.trim()
              : _inferMimeType(resolvedName);
      final fileKind = VaultFileKind.detect(
        fileName: resolvedName,
        mimeType: resolvedMime,
      );

      final item = VaultFileItem(
        id: id,
        originalName: resolvedName,
        mimeType: resolvedMime,
        encryptedFileName: encryptedFileName,
        ivBase64: meta.ivBase64,
        fileKind: fileKind,
        originalSizeBytes: meta.originalSize,
        encryptedSizeBytes: meta.encryptedSize,
        folderId: folderId,
        relativePath: relativePath,
        sourceUri: sourceUri,
        importedAt: (importedAt ?? DateTime.now()).toUtc(),
      );

      await _runSerializedMutation<void>(() async {
        _files.add(item);
        await _persistEncryptedIndex();
      });
      notifyListeners();
      return item;
    } catch (_) {
      await _safeDelete(destFile);
      rethrow;
    }
  }

  /// Streams, encrypts, and cleans up staged temp copies for a batch of picked
  /// documents or device folder files.
  Future<({List<VaultFileItem> imported, List<String> importedUris, int failed, bool cancelled})>
      importPickedFiles({
    required List<PickedExternalFile> files,
    String? folderId,
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    await init();
    final imported = <VaultFileItem>[];
    final importedUris = <String>[];
    var failed = 0;
    var cancelled = false;
    final total = files.length;

    for (var i = 0; i < total; i++) {
      if (isCancelled?.call() == true) {
        cancelled = true;
        break;
      }

      final picked = files[i];
      File? stagedFile;
      var ownsTempFile = false;

      try {
        if (picked.tempPath != null && picked.tempPath!.isNotEmpty) {
          stagedFile = File(picked.tempPath!);
          ownsTempFile = picked.tempPath!.contains('saf_stage');
        } else if (picked.uri.isNotEmpty) {
          final staged = await platform.copyContentUriToTemp(picked.uri);
          if (staged != null) {
            stagedFile = File(staged.tempPath);
            ownsTempFile = true;
          }
        }

        if (stagedFile == null || !await stagedFile.exists()) {
          failed++;
          continue;
        }

        final item = await importLocalFile(
          sourceFile: stagedFile,
          originalName: picked.displayName,
          mimeType: picked.mimeType,
          folderId: folderId,
          relativePath: picked.relativePath,
          sourceUri: picked.uri.isNotEmpty ? picked.uri : null,
        );
        imported.add(item);
        if (picked.uri.isNotEmpty) {
          importedUris.add(picked.uri);
        }
      } catch (_) {
        failed++;
      } finally {
        if (ownsTempFile && stagedFile != null) {
          await _safeDelete(stagedFile);
        }
        onProgress?.call(i + 1, total);
      }
    }

    return (
      imported: List<VaultFileItem>.unmodifiable(imported),
      importedUris: List<String>.unmodifiable(importedUris),
      failed: failed,
      cancelled: cancelled,
    );
  }

  Future<Uint8List> readFileBytes(VaultFileItem item) async {
    await init();
    final file = _encryptedFileFor(item);
    if (!await file.exists()) {
      throw FileSystemException('Encrypted vault file not found', file.path);
    }
    return cryptoService.decryptFileToBytes(file, item.ivBase64);
  }

  /// Writes a short-lived private decrypted file inside `secure_preview`
  /// specifically for Android's native `PdfRenderer` (which requires a
  /// seekable file descriptor). Callers MUST invoke [cleanupPreviewCache] when
  /// closing the viewer (and vault auto-lock also sweeps it automatically).
  Future<File> materializeSecurePdfPreview(VaultFileItem item) async {
    await init();
    final previewDir = _previewCacheDir;
    await previewDir.create(recursive: true);
    await _ensureNomedia(previewDir);

    final outFile = File(p.join(previewDir.path, '${_uuid.v4()}.pdf'));
    final encFile = _encryptedFileFor(item);
    final sink = outFile.openWrite();
    try {
      await for (final chunk in cryptoService.decryptFileStream(
        encFile,
        item.ivBase64,
      )) {
        sink.add(chunk);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    return outFile;
  }

  Future<void> cleanupPreviewCache() async {
    final dir = _vaultDir;
    if (dir == null) return;
    final previewDir = Directory(p.join(dir.path, _previewCacheDirName));
    if (await previewDir.exists()) {
      try {
        await previewDir.delete(recursive: true);
      } catch (_) {}
    }
  }

  Future<String> exportFileToDevice(
    VaultFileItem item, {
    String subFolder = '',
  }) async {
    await init();
    final encFile = _encryptedFileFor(item);
    if (!await encFile.exists()) {
      throw FileSystemException('Encrypted file not found', encFile.path);
    }

    final stream = cryptoService.decryptFileStream(
      encFile,
      item.ivBase64,
      chunkSize: exportChunkSizeBytes,
    );
    return platform.exportEncryptedStream(
      displayName: item.originalName,
      mimeType: item.mimeType,
      subFolder: subFolder,
      decryptedStream: stream,
    );
  }

  Future<void> deleteFilePermanently(VaultFileItem item) async {
    await init();
    await _runSerializedMutation<void>(() async {
      await _safeDelete(_encryptedFileFor(item));
      _files.removeWhere((f) => f.id == item.id);
      await _persistEncryptedIndex();
    });
    notifyListeners();
  }

  Future<bool> deleteOriginalDocumentUri(String uri) =>
      platform.deleteDocumentUri(uri);

  // ---------------------------------------------------------------------------
  // Internal Storage Helpers
  // ---------------------------------------------------------------------------

  Directory get _requireVaultDir {
    final dir = _vaultDir;
    if (dir == null) {
      throw StateError('FileVaultService has not been initialized.');
    }
    return dir;
  }

  Directory get _documentsDir =>
      Directory(p.join(_requireVaultDir.path, _documentsDirName));

  Directory get _foldersDir =>
      Directory(p.join(_requireVaultDir.path, _foldersDirName));

  Directory get _previewCacheDir =>
      Directory(p.join(_requireVaultDir.path, _previewCacheDirName));

  File _encryptedFileFor(VaultFileItem item) {
    final dir = item.folderId == null ? _documentsDir : _foldersDir;
    return File(p.join(dir.path, item.encryptedFileName));
  }

  Future<void> _ensureNomedia(Directory dir) async {
    final file = File(p.join(dir.path, _nomediaFileName));
    if (!await file.exists()) {
      await file.create(recursive: true);
    }
  }

  Future<({List<VaultFileItem> files, List<VaultFolder> folders})>
      _loadEncryptedIndex(Directory vaultDir) async {
    final file = File(p.join(vaultDir.path, _indexFileName));
    if (!await file.exists()) {
      return (files: <VaultFileItem>[], folders: <VaultFolder>[]);
    }
    final raw = await file.readAsBytes();
    if (raw.isEmpty) {
      return (files: <VaultFileItem>[], folders: <VaultFolder>[]);
    }

    final plain = await cryptoService.decryptBytesWithIvPrefix(raw);
    final decoded = jsonDecode(utf8.decode(plain));
    if (decoded is! Map<String, dynamic>) {
      return (files: <VaultFileItem>[], folders: <VaultFolder>[]);
    }

    final rawFiles = decoded['files'];
    final files = rawFiles is List<dynamic>
        ? rawFiles
            .map(
              (dynamic e) =>
                  VaultFileItem.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList(growable: true)
        : <VaultFileItem>[];

    final rawFolders = decoded['folders'];
    final folders = rawFolders is List<dynamic>
        ? rawFolders
            .map(
              (dynamic e) =>
                  VaultFolder.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList(growable: true)
        : <VaultFolder>[];

    return (files: files, folders: folders);
  }

  Future<void> _persistEncryptedIndex() async {
    final vaultDir = _requireVaultDir;
    final payload = <String, dynamic>{
      'version': 1,
      'folders': _folders.map((f) => f.toJson()).toList(growable: false),
      'files': _files.map((f) => f.toJson()).toList(growable: false),
    };
    final plainBytes = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    final encrypted = await cryptoService.encryptBytesWithIvPrefix(plainBytes);
    final indexFile = File(p.join(vaultDir.path, _indexFileName));
    final tmpFile = File('${indexFile.path}.${_uuid.v4()}.tmp');
    try {
      await tmpFile.writeAsBytes(encrypted, flush: true);
      await tmpFile.rename(indexFile.path);
    } catch (_) {
      await _safeDelete(tmpFile);
      rethrow;
    }
  }

  Future<T> _runSerializedMutation<T>(Future<T> Function() action) {
    final previous = _mutationQueue;
    final completer = Completer<T>();
    Future<void> run() async {
      try {
        final result = await action();
        completer.complete(result);
      } catch (e, st) {
        completer.completeError(e, st);
      }
    }

    final next = previous == null ? run() : previous.then((_) => run());
    _mutationQueue = next;
    next.whenComplete(() {
      if (identical(_mutationQueue, next)) {
        _mutationQueue = null;
      }
    });
    return completer.future;
  }

  Future<void> _safeDelete(File? file) async {
    if (file == null) return;
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  String _inferMimeType(String fileName) {
    switch (p.extension(fileName).toLowerCase()) {
      case '.pdf':
        return 'application/pdf';
      case '.doc':
        return 'application/msword';
      case '.docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case '.xls':
        return 'application/vnd.ms-excel';
      case '.xlsx':
        return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      case '.ppt':
        return 'application/vnd.ms-powerpoint';
      case '.pptx':
        return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      case '.txt':
      case '.log':
      case '.md':
        return 'text/plain';
      case '.csv':
        return 'text/csv';
      case '.json':
        return 'application/json';
      case '.zip':
        return 'application/zip';
      case '.jpg':
      case '.jpeg':
        return 'image/jpeg';
      case '.png':
        return 'image/png';
      case '.mp4':
        return 'video/mp4';
      default:
        return 'application/octet-stream';
    }
  }
}
