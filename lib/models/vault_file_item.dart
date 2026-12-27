import 'package:path/path.dart' as p;

/// Classification of encrypted files stored inside the Documents or Folders vault.
enum VaultFileKind {
  pdf,
  doc,
  xls,
  ppt,
  text,
  image,
  video,
  archive,
  other;

  static VaultFileKind detect({
    required String fileName,
    String? mimeType,
  }) {
    final ext = p.extension(fileName).toLowerCase();
    final mime = (mimeType ?? '').toLowerCase();

    if (ext == '.pdf' || mime == 'application/pdf') {
      return VaultFileKind.pdf;
    }
    if (ext == '.doc' ||
        ext == '.docx' ||
        ext == '.rtf' ||
        ext == '.odt' ||
        mime.contains('wordprocessingml') ||
        mime == 'application/msword') {
      return VaultFileKind.doc;
    }
    if (ext == '.xls' ||
        ext == '.xlsx' ||
        ext == '.ods' ||
        ext == '.csv' ||
        mime.contains('spreadsheetml') ||
        mime == 'application/vnd.ms-excel') {
      return VaultFileKind.xls;
    }
    if (ext == '.ppt' ||
        ext == '.pptx' ||
        ext == '.odp' ||
        mime.contains('presentationml') ||
        mime == 'application/vnd.ms-powerpoint') {
      return VaultFileKind.ppt;
    }
    if (ext == '.txt' ||
        ext == '.md' ||
        ext == '.json' ||
        ext == '.xml' ||
        ext == '.log' ||
        ext == '.yaml' ||
        ext == '.yml' ||
        mime.startsWith('text/')) {
      return VaultFileKind.text;
    }
    if (ext == '.jpg' ||
        ext == '.jpeg' ||
        ext == '.png' ||
        ext == '.webp' ||
        ext == '.gif' ||
        ext == '.heic' ||
        ext == '.bmp' ||
        mime.startsWith('image/')) {
      return VaultFileKind.image;
    }
    if (ext == '.mp4' ||
        ext == '.mkv' ||
        ext == '.mov' ||
        ext == '.webm' ||
        ext == '.3gp' ||
        ext == '.avi' ||
        mime.startsWith('video/')) {
      return VaultFileKind.video;
    }
    if (ext == '.zip' ||
        ext == '.rar' ||
        ext == '.7z' ||
        ext == '.tar' ||
        ext == '.gz' ||
        mime.contains('zip') ||
        mime.contains('archive')) {
      return VaultFileKind.archive;
    }
    return VaultFileKind.other;
  }

  static VaultFileKind fromString(String value) {
    final normalized = value.trim().toLowerCase();
    for (final kind in VaultFileKind.values) {
      if (kind.name == normalized) return kind;
    }
    return VaultFileKind.other;
  }
}

/// Encrypted private folder inside the Folders Vault module (either created
/// manually or imported/hidden from device storage via Android SAF).
class VaultFolder {
  final String id;
  final String name;
  final String? sourceTreeUri;
  final DateTime createdAt;

  const VaultFolder({
    required this.id,
    required this.name,
    this.sourceTreeUri,
    required this.createdAt,
  });

  VaultFolder copyWith({
    String? id,
    String? name,
    String? sourceTreeUri,
    DateTime? createdAt,
  }) {
    return VaultFolder(
      id: id ?? this.id,
      name: name ?? this.name,
      sourceTreeUri: sourceTreeUri ?? this.sourceTreeUri,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        if (sourceTreeUri != null) 'sourceTreeUri': sourceTreeUri,
        'createdAt': createdAt.toUtc().toIso8601String(),
      };

  factory VaultFolder.fromJson(Map<String, dynamic> json) {
    return VaultFolder(
      id: json['id'] as String,
      name: json['name'] as String,
      sourceTreeUri: json['sourceTreeUri'] as String?,
      createdAt: DateTime.parse(json['createdAt'] as String).toUtc(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is VaultFolder &&
        other.id == id &&
        other.name == name &&
        other.sourceTreeUri == sourceTreeUri &&
        other.createdAt.isAtSameMomentAs(createdAt);
  }

  @override
  int get hashCode => Object.hash(id, name, sourceTreeUri, createdAt.toUtc());
}

/// Encrypted document or folder file stored inside `vault/documents/` or `vault/folders/`.
class VaultFileItem {
  static const Object _sentinel = Object();

  final String id;
  final String originalName;
  final String mimeType;
  final String encryptedFileName;
  final String ivBase64;
  final VaultFileKind fileKind;
  final int originalSizeBytes;
  final int encryptedSizeBytes;

  /// `null` means this file lives in the top-level **Documents** vault;
  /// non-null means this file belongs to the [VaultFolder] with that ID.
  final String? folderId;

  /// Relative subpath preserved when importing a nested device folder
  /// (e.g., `2026/Q4/report.pdf`).
  final String? relativePath;
  final String? sourceUri;
  final DateTime importedAt;

  const VaultFileItem({
    required this.id,
    required this.originalName,
    required this.mimeType,
    required this.encryptedFileName,
    required this.ivBase64,
    required this.fileKind,
    required this.originalSizeBytes,
    this.encryptedSizeBytes = 0,
    this.folderId,
    this.relativePath,
    this.sourceUri,
    required this.importedAt,
  });

  String get extension {
    final ext = p.extension(originalName);
    if (ext.isEmpty) return '';
    return ext.substring(1).toUpperCase();
  }

  bool get isDocumentVaultItem => folderId == null;

  VaultFileItem copyWith({
    String? id,
    String? originalName,
    String? mimeType,
    String? encryptedFileName,
    String? ivBase64,
    VaultFileKind? fileKind,
    int? originalSizeBytes,
    int? encryptedSizeBytes,
    Object? folderId = _sentinel,
    Object? relativePath = _sentinel,
    Object? sourceUri = _sentinel,
    DateTime? importedAt,
  }) {
    return VaultFileItem(
      id: id ?? this.id,
      originalName: originalName ?? this.originalName,
      mimeType: mimeType ?? this.mimeType,
      encryptedFileName: encryptedFileName ?? this.encryptedFileName,
      ivBase64: ivBase64 ?? this.ivBase64,
      fileKind: fileKind ?? this.fileKind,
      originalSizeBytes: originalSizeBytes ?? this.originalSizeBytes,
      encryptedSizeBytes: encryptedSizeBytes ?? this.encryptedSizeBytes,
      folderId:
          identical(folderId, _sentinel) ? this.folderId : folderId as String?,
      relativePath: identical(relativePath, _sentinel)
          ? this.relativePath
          : relativePath as String?,
      sourceUri: identical(sourceUri, _sentinel)
          ? this.sourceUri
          : sourceUri as String?,
      importedAt: importedAt ?? this.importedAt,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'originalName': originalName,
        'mimeType': mimeType,
        'encryptedFileName': encryptedFileName,
        'ivBase64': ivBase64,
        'fileKind': fileKind.name,
        'originalSizeBytes': originalSizeBytes,
        'encryptedSizeBytes': encryptedSizeBytes,
        if (folderId != null) 'folderId': folderId,
        if (relativePath != null) 'relativePath': relativePath,
        if (sourceUri != null) 'sourceUri': sourceUri,
        'importedAt': importedAt.toUtc().toIso8601String(),
      };

  factory VaultFileItem.fromJson(Map<String, dynamic> json) {
    final originalName = json['originalName'] as String;
    final mimeType =
        (json['mimeType'] as String?) ?? 'application/octet-stream';
    final rawKind = json['fileKind'] as String?;
    return VaultFileItem(
      id: json['id'] as String,
      originalName: originalName,
      mimeType: mimeType,
      encryptedFileName: json['encryptedFileName'] as String,
      ivBase64: json['ivBase64'] as String,
      fileKind: rawKind != null
          ? VaultFileKind.fromString(rawKind)
          : VaultFileKind.detect(fileName: originalName, mimeType: mimeType),
      originalSizeBytes: (json['originalSizeBytes'] as num).toInt(),
      encryptedSizeBytes: (json['encryptedSizeBytes'] as num?)?.toInt() ?? 0,
      folderId: json['folderId'] as String?,
      relativePath: json['relativePath'] as String?,
      sourceUri: json['sourceUri'] as String?,
      importedAt: DateTime.parse(json['importedAt'] as String).toUtc(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is VaultFileItem &&
        other.id == id &&
        other.originalName == originalName &&
        other.mimeType == mimeType &&
        other.encryptedFileName == encryptedFileName &&
        other.ivBase64 == ivBase64 &&
        other.fileKind == fileKind &&
        other.originalSizeBytes == originalSizeBytes &&
        other.encryptedSizeBytes == encryptedSizeBytes &&
        other.folderId == folderId &&
        other.relativePath == relativePath &&
        other.sourceUri == sourceUri &&
        other.importedAt.isAtSameMomentAs(importedAt);
  }

  @override
  int get hashCode => Object.hash(
        id,
        originalName,
        mimeType,
        encryptedFileName,
        ivBase64,
        fileKind,
        originalSizeBytes,
        encryptedSizeBytes,
        folderId,
        relativePath,
        sourceUri,
        importedAt.toUtc(),
      );
}

/// Descriptor returned by Android SAF when picking documents or a device folder.
class PickedExternalFile {
  final String uri;
  final String displayName;
  final String mimeType;
  final int sizeBytes;
  final String? tempPath;
  final String? relativePath;

  const PickedExternalFile({
    required this.uri,
    required this.displayName,
    required this.mimeType,
    required this.sizeBytes,
    this.tempPath,
    this.relativePath,
  });

  factory PickedExternalFile.fromPlatformMap(Map<Object?, Object?> map) {
    return PickedExternalFile(
      uri: (map['uri'] as String?) ?? '',
      displayName: (map['displayName'] as String?) ?? 'file',
      mimeType: (map['mimeType'] as String?) ?? 'application/octet-stream',
      sizeBytes: (map['sizeBytes'] as num?)?.toInt() ?? 0,
      tempPath: map['tempPath'] as String?,
      relativePath: map['relativePath'] as String?,
    );
  }
}

class PickedExternalFolder {
  final String folderName;
  final String treeUri;
  final List<PickedExternalFile> files;

  const PickedExternalFolder({
    required this.folderName,
    required this.treeUri,
    required this.files,
  });

  factory PickedExternalFolder.fromPlatformMap(Map<Object?, Object?> map) {
    final rawFiles = map['files'];
    final parsedFiles = <PickedExternalFile>[];
    if (rawFiles is List<Object?>) {
      for (final entry in rawFiles) {
        if (entry is Map<Object?, Object?>) {
          parsedFiles.add(PickedExternalFile.fromPlatformMap(entry));
        }
      }
    }
    return PickedExternalFolder(
      folderName: (map['folderName'] as String?) ?? 'Folder',
      treeUri: (map['treeUri'] as String?) ?? '',
      files: List<PickedExternalFile>.unmodifiable(parsedFiles),
    );
  }
}

class FileVaultStorageStats {
  final int documentsCount;
  final int documentsBytes;
  final int foldersCount;
  final int folderFilesCount;
  final int folderFilesBytes;

  const FileVaultStorageStats({
    this.documentsCount = 0,
    this.documentsBytes = 0,
    this.foldersCount = 0,
    this.folderFilesCount = 0,
    this.folderFilesBytes = 0,
  });

  int get totalFiles => documentsCount + folderFilesCount;
  int get totalBytes => documentsBytes + folderFilesBytes;
}

class FileDuplicateScanResult {
  final List<PickedExternalFile> uniqueFiles;
  final List<PickedExternalFile> duplicateFiles;

  const FileDuplicateScanResult({
    required this.uniqueFiles,
    required this.duplicateFiles,
  });

  bool get hasDuplicates => duplicateFiles.isNotEmpty;
  bool get allDuplicates => duplicateFiles.isNotEmpty && uniqueFiles.isEmpty;
  int get totalCount => uniqueFiles.length + duplicateFiles.length;
}
