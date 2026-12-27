import 'vault_file_item.dart';
import 'vault_item.dart';

/// Universal sort options available across Gallery, Documents, and Folders.
enum VaultSortOrder {
  dateNewest,
  dateOldest,
  sizeLargest,
  sizeSmallest,
  fileType,
  nameAsc,
}

/// Filter chips for the encrypted Gallery (`Pribadi`, `Other`, `Semua Media`).
enum GalleryMediaFilter {
  all,
  photos,
  videos,
}

/// Filter chips for the encrypted Documents Vault.
enum DocumentTypeFilter {
  all,
  pdf,
  doc,
  xls,
  ppt,
  other,
}

/// Filter chips inside a Private Folder (supports mixed media & documents).
enum FolderFileFilter {
  all,
  photos,
  videos,
  pdf,
  doc,
  xls,
  other,
}

class VaultFilterSortEngine {
  VaultFilterSortEngine._();

  static List<VaultItem> applyGalleryFilterAndSort(
    List<VaultItem> items, {
    required GalleryMediaFilter filter,
    required VaultSortOrder sortOrder,
  }) {
    final filtered = items.where((item) {
      switch (filter) {
        case GalleryMediaFilter.all:
          return true;
        case GalleryMediaFilter.photos:
          return item.mediaType == VaultMediaType.image;
        case GalleryMediaFilter.videos:
          return item.mediaType == VaultMediaType.video;
      }
    }).toList();

    filtered.sort((a, b) {
      switch (sortOrder) {
        case VaultSortOrder.dateNewest:
          return b.importedAt.compareTo(a.importedAt);
        case VaultSortOrder.dateOldest:
          return a.importedAt.compareTo(b.importedAt);
        case VaultSortOrder.sizeLargest:
          return b.originalSizeBytes.compareTo(a.originalSizeBytes);
        case VaultSortOrder.sizeSmallest:
          return a.originalSizeBytes.compareTo(b.originalSizeBytes);
        case VaultSortOrder.fileType:
          final typeCmp = a.mediaType.name.compareTo(b.mediaType.name);
          if (typeCmp != 0) return typeCmp;
          final extCmp = _extensionOf(a.originalName)
              .compareTo(_extensionOf(b.originalName));
          if (extCmp != 0) return extCmp;
          return b.importedAt.compareTo(a.importedAt);
        case VaultSortOrder.nameAsc:
          return a.originalName
              .toLowerCase()
              .compareTo(b.originalName.toLowerCase());
      }
    });

    return filtered;
  }

  static List<VaultFileItem> applyDocumentFilterAndSort(
    List<VaultFileItem> items, {
    required DocumentTypeFilter filter,
    required VaultSortOrder sortOrder,
    String searchQuery = '',
  }) {
    final query = searchQuery.trim().toLowerCase();
    final filtered = items.where((item) {
      if (query.isNotEmpty &&
          !item.originalName.toLowerCase().contains(query) &&
          !item.extension.toLowerCase().contains(query)) {
        return false;
      }
      switch (filter) {
        case DocumentTypeFilter.all:
          return true;
        case DocumentTypeFilter.pdf:
          return item.fileKind == VaultFileKind.pdf;
        case DocumentTypeFilter.doc:
          return item.fileKind == VaultFileKind.doc;
        case DocumentTypeFilter.xls:
          return item.fileKind == VaultFileKind.xls;
        case DocumentTypeFilter.ppt:
          return item.fileKind == VaultFileKind.ppt;
        case DocumentTypeFilter.other:
          return item.fileKind != VaultFileKind.pdf &&
              item.fileKind != VaultFileKind.doc &&
              item.fileKind != VaultFileKind.xls &&
              item.fileKind != VaultFileKind.ppt;
      }
    }).toList();

    _sortFileItems(filtered, sortOrder);
    return filtered;
  }

  static List<VaultFileItem> applyFolderFilesFilterAndSort(
    List<VaultFileItem> items, {
    required FolderFileFilter filter,
    required VaultSortOrder sortOrder,
    String searchQuery = '',
  }) {
    final query = searchQuery.trim().toLowerCase();
    final filtered = items.where((item) {
      if (query.isNotEmpty &&
          !item.originalName.toLowerCase().contains(query) &&
          !(item.relativePath?.toLowerCase().contains(query) ?? false)) {
        return false;
      }
      switch (filter) {
        case FolderFileFilter.all:
          return true;
        case FolderFileFilter.photos:
          return item.fileKind == VaultFileKind.image;
        case FolderFileFilter.videos:
          return item.fileKind == VaultFileKind.video;
        case FolderFileFilter.pdf:
          return item.fileKind == VaultFileKind.pdf;
        case FolderFileFilter.doc:
          return item.fileKind == VaultFileKind.doc;
        case FolderFileFilter.xls:
          return item.fileKind == VaultFileKind.xls;
        case FolderFileFilter.other:
          return item.fileKind != VaultFileKind.image &&
              item.fileKind != VaultFileKind.video &&
              item.fileKind != VaultFileKind.pdf &&
              item.fileKind != VaultFileKind.doc &&
              item.fileKind != VaultFileKind.xls;
      }
    }).toList();

    _sortFileItems(filtered, sortOrder);
    return filtered;
  }

  static List<VaultFolder> sortFolders(
    List<VaultFolder> folders, {
    required Map<String, int> folderBytesById,
    required VaultSortOrder sortOrder,
  }) {
    final copy = List<VaultFolder>.from(folders);
    copy.sort((a, b) {
      switch (sortOrder) {
        case VaultSortOrder.dateNewest:
          return b.createdAt.compareTo(a.createdAt);
        case VaultSortOrder.dateOldest:
          return a.createdAt.compareTo(b.createdAt);
        case VaultSortOrder.sizeLargest:
          return (folderBytesById[b.id] ?? 0)
              .compareTo(folderBytesById[a.id] ?? 0);
        case VaultSortOrder.sizeSmallest:
          return (folderBytesById[a.id] ?? 0)
              .compareTo(folderBytesById[b.id] ?? 0);
        case VaultSortOrder.fileType:
        case VaultSortOrder.nameAsc:
          return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      }
    });
    return copy;
  }

  static void _sortFileItems(
    List<VaultFileItem> items,
    VaultSortOrder sortOrder,
  ) {
    items.sort((a, b) {
      switch (sortOrder) {
        case VaultSortOrder.dateNewest:
          return b.importedAt.compareTo(a.importedAt);
        case VaultSortOrder.dateOldest:
          return a.importedAt.compareTo(b.importedAt);
        case VaultSortOrder.sizeLargest:
          return b.originalSizeBytes.compareTo(a.originalSizeBytes);
        case VaultSortOrder.sizeSmallest:
          return a.originalSizeBytes.compareTo(b.originalSizeBytes);
        case VaultSortOrder.fileType:
          final kindCmp = a.fileKind.index.compareTo(b.fileKind.index);
          if (kindCmp != 0) return kindCmp;
          final extCmp = a.extension.compareTo(b.extension);
          if (extCmp != 0) return extCmp;
          return a.originalName
              .toLowerCase()
              .compareTo(b.originalName.toLowerCase());
        case VaultSortOrder.nameAsc:
          return a.originalName
              .toLowerCase()
              .compareTo(b.originalName.toLowerCase());
      }
    });
  }

  static String _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return '';
    return name.substring(dot + 1).toLowerCase();
  }
}
