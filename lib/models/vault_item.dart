enum VaultCategory {
  pribadi('pribadi', 'Pribadi'),
  other('other', 'Other');

  final String folderName;
  final String label;

  const VaultCategory(this.folderName, this.label);

  static VaultCategory fromFolderName(String name) {
    final normalized = name.trim().toLowerCase();
    for (final category in VaultCategory.values) {
      if (category.folderName == normalized) {
        return category;
      }
    }
    throw ArgumentError.value(
      name,
      'name',
      'Unknown VaultCategory folder name',
    );
  }
}

enum VaultMediaType {
  image,
  video;

  static VaultMediaType fromString(String value) {
    final normalized = value.trim().toLowerCase();
    for (final type in VaultMediaType.values) {
      if (type.name == normalized) {
        return type;
      }
    }
    throw ArgumentError.value(value, 'value', 'Unknown VaultMediaType');
  }
}

class VaultAlbum {
  final String id;
  final String name;
  final VaultCategory category;
  final DateTime createdAt;

  const VaultAlbum({
    required this.id,
    required this.name,
    required this.category,
    required this.createdAt,
  });

  VaultAlbum copyWith({
    String? id,
    String? name,
    VaultCategory? category,
    DateTime? createdAt,
  }) {
    return VaultAlbum(
      id: id ?? this.id,
      name: name ?? this.name,
      category: category ?? this.category,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'category': category.folderName,
      'createdAt': createdAt.toUtc().toIso8601String(),
    };
  }

  factory VaultAlbum.fromJson(Map<String, dynamic> json) {
    return VaultAlbum(
      id: json['id'] as String,
      name: json['name'] as String,
      category: VaultCategory.fromFolderName(json['category'] as String),
      createdAt: DateTime.parse(json['createdAt'] as String).toUtc(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is VaultAlbum &&
        other.id == id &&
        other.name == name &&
        other.category == category &&
        other.createdAt.isAtSameMomentAs(createdAt);
  }

  @override
  int get hashCode => Object.hash(id, name, category, createdAt.toUtc());

  @override
  String toString() =>
      'VaultAlbum(id: $id, name: $name, category: ${category.folderName})';
}

class VaultItem {
  static const Object _sentinel = Object();

  final String id;
  final String originalName;
  final String mimeType;
  final String encryptedFileName;
  final String ivBase64;
  final String? encryptedThumbName;
  final String? thumbIvBase64;
  final VaultMediaType mediaType;
  final VaultCategory category;
  final String? albumId;
  final String? sourceAssetId;
  final int originalSizeBytes;
  final int encryptedSizeBytes;
  final int width;
  final int height;
  final int durationMs;
  final DateTime importedAt;

  const VaultItem({
    required this.id,
    required this.originalName,
    required this.mimeType,
    required this.encryptedFileName,
    required this.ivBase64,
    this.encryptedThumbName,
    this.thumbIvBase64,
    required this.mediaType,
    required this.category,
    this.albumId,
    this.sourceAssetId,
    required this.originalSizeBytes,
    this.encryptedSizeBytes = 0,
    this.width = 0,
    this.height = 0,
    this.durationMs = 0,
    required this.importedAt,
  });

  bool get isVideo => mediaType == VaultMediaType.video;
  bool get isImage => mediaType == VaultMediaType.image;

  VaultItem copyWith({
    String? id,
    String? originalName,
    String? mimeType,
    String? encryptedFileName,
    String? ivBase64,
    Object? encryptedThumbName = _sentinel,
    Object? thumbIvBase64 = _sentinel,
    VaultMediaType? mediaType,
    VaultCategory? category,
    Object? albumId = _sentinel,
    Object? sourceAssetId = _sentinel,
    int? originalSizeBytes,
    int? encryptedSizeBytes,
    int? width,
    int? height,
    int? durationMs,
    DateTime? importedAt,
  }) {
    return VaultItem(
      id: id ?? this.id,
      originalName: originalName ?? this.originalName,
      mimeType: mimeType ?? this.mimeType,
      encryptedFileName: encryptedFileName ?? this.encryptedFileName,
      ivBase64: ivBase64 ?? this.ivBase64,
      encryptedThumbName: identical(encryptedThumbName, _sentinel)
          ? this.encryptedThumbName
          : encryptedThumbName as String?,
      thumbIvBase64: identical(thumbIvBase64, _sentinel)
          ? this.thumbIvBase64
          : thumbIvBase64 as String?,
      mediaType: mediaType ?? this.mediaType,
      category: category ?? this.category,
      albumId: identical(albumId, _sentinel)
          ? this.albumId
          : albumId as String?,
      sourceAssetId: identical(sourceAssetId, _sentinel)
          ? this.sourceAssetId
          : sourceAssetId as String?,
      originalSizeBytes: originalSizeBytes ?? this.originalSizeBytes,
      encryptedSizeBytes: encryptedSizeBytes ?? this.encryptedSizeBytes,
      width: width ?? this.width,
      height: height ?? this.height,
      durationMs: durationMs ?? this.durationMs,
      importedAt: importedAt ?? this.importedAt,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'originalName': originalName,
      'mimeType': mimeType,
      'encryptedFileName': encryptedFileName,
      'ivBase64': ivBase64,
      'encryptedThumbName': encryptedThumbName,
      'thumbIvBase64': thumbIvBase64,
      'mediaType': mediaType.name,
      'category': category.folderName,
      if (albumId != null) 'albumId': albumId,
      if (sourceAssetId != null) 'sourceAssetId': sourceAssetId,
      'originalSizeBytes': originalSizeBytes,
      'encryptedSizeBytes': encryptedSizeBytes,
      'width': width,
      'height': height,
      'durationMs': durationMs,
      'importedAt': importedAt.toUtc().toIso8601String(),
    };
  }

  factory VaultItem.fromJson(Map<String, dynamic> json) {
    return VaultItem(
      id: json['id'] as String,
      originalName: json['originalName'] as String,
      mimeType: json['mimeType'] as String,
      encryptedFileName: json['encryptedFileName'] as String,
      ivBase64: json['ivBase64'] as String,
      encryptedThumbName: json['encryptedThumbName'] as String?,
      thumbIvBase64: json['thumbIvBase64'] as String?,
      mediaType: VaultMediaType.fromString(json['mediaType'] as String),
      category: VaultCategory.fromFolderName(json['category'] as String),
      albumId: json['albumId'] as String?,
      sourceAssetId: json['sourceAssetId'] as String?,
      originalSizeBytes: (json['originalSizeBytes'] as num).toInt(),
      encryptedSizeBytes: (json['encryptedSizeBytes'] as num?)?.toInt() ?? 0,
      width: (json['width'] as num?)?.toInt() ?? 0,
      height: (json['height'] as num?)?.toInt() ?? 0,
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      importedAt: DateTime.parse(json['importedAt'] as String).toUtc(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is VaultItem &&
        other.id == id &&
        other.originalName == originalName &&
        other.mimeType == mimeType &&
        other.encryptedFileName == encryptedFileName &&
        other.ivBase64 == ivBase64 &&
        other.encryptedThumbName == encryptedThumbName &&
        other.thumbIvBase64 == thumbIvBase64 &&
        other.mediaType == mediaType &&
        other.category == category &&
        other.albumId == albumId &&
        other.sourceAssetId == sourceAssetId &&
        other.originalSizeBytes == originalSizeBytes &&
        other.encryptedSizeBytes == encryptedSizeBytes &&
        other.width == width &&
        other.height == height &&
        other.durationMs == durationMs &&
        other.importedAt.isAtSameMomentAs(importedAt);
  }

  @override
  int get hashCode => Object.hash(
        id,
        originalName,
        mimeType,
        encryptedFileName,
        ivBase64,
        encryptedThumbName,
        thumbIvBase64,
        mediaType,
        category,
        albumId,
        sourceAssetId,
        originalSizeBytes,
        encryptedSizeBytes,
        width,
        height,
        durationMs,
        importedAt.toUtc(),
      );

  @override
  String toString() =>
      'VaultItem(id: $id, name: $originalName, type: ${mediaType.name}, category: ${category.folderName}, albumId: $albumId)';
}

class VaultStorageStats {
  final int totalBytes;
  final int pribadiBytes;
  final int otherBytes;
  final int totalItems;
  final int pribadiItems;
  final int otherItems;
  final int imageCount;
  final int videoCount;

  const VaultStorageStats({
    this.totalBytes = 0,
    this.pribadiBytes = 0,
    this.otherBytes = 0,
    this.totalItems = 0,
    this.pribadiItems = 0,
    this.otherItems = 0,
    this.imageCount = 0,
    this.videoCount = 0,
  });

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = <String>['B', 'KB', 'MB', 'GB', 'TB'];
    var value = bytes.toDouble();
    var unitIndex = 0;
    while (value >= 1024 && unitIndex < units.length - 1) {
      value /= 1024;
      unitIndex++;
    }
    if (unitIndex == 0) {
      return '$bytes B';
    }
    final decimals = unitIndex >= 3 ? 2 : 1;
    return '${value.toStringAsFixed(decimals)} ${units[unitIndex]}';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is VaultStorageStats &&
        other.totalBytes == totalBytes &&
        other.pribadiBytes == pribadiBytes &&
        other.otherBytes == otherBytes &&
        other.totalItems == totalItems &&
        other.pribadiItems == pribadiItems &&
        other.otherItems == otherItems &&
        other.imageCount == imageCount &&
        other.videoCount == videoCount;
  }

  @override
  int get hashCode => Object.hash(
        totalBytes,
        pribadiBytes,
        otherBytes,
        totalItems,
        pribadiItems,
        otherItems,
        imageCount,
        videoCount,
      );
}

class ImportResult {
  final List<VaultItem> importedItems;
  final List<String> sourceAssetIds;
  final int failedCount;
  final bool cancelled;

  const ImportResult({
    required this.importedItems,
    required this.sourceAssetIds,
    this.failedCount = 0,
    this.cancelled = false,
  });
}
