import 'dart:async';

import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_filter_sort.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/screens/converter_screen.dart';
import 'package:kurs_converter/screens/media_picker_screen.dart';
import 'package:kurs_converter/screens/photo_viewer_screen.dart';
import 'package:kurs_converter/screens/settings_screen.dart';
import 'package:kurs_converter/screens/vault_album_screen.dart';
import 'package:kurs_converter/screens/video_viewer_screen.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:kurs_converter/widgets/vault_album_dialogs.dart';
import 'package:kurs_converter/widgets/vault_filter_sort_bar.dart';
import 'package:kurs_converter/widgets/vault_import_runner.dart';
import 'package:kurs_converter/widgets/vault_item_actions_sheet.dart';
import 'package:kurs_converter/widgets/vault_media_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

/// Main encrypted Gallery screen with three tabs:
/// `Pribadi`/`Personal`, `Other`, and `Semua Media`/`All Media`,
/// plus encrypted custom Vault Albums, universal Filter & Sort, and 1-tap backup.
class VaultScreen extends StatefulWidget {
  const VaultScreen({
    super.key,
    required this.services,
    this.galleryAlbumsLoader,
  });

  final AppServices services;
  final GalleryAlbumsLoader? galleryAlbumsLoader;

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen>
    with SingleTickerProviderStateMixin {
  static const int _allMediaTabIndex = 2;

  late final TabController _tabController;
  final VaultThumbnailMemoryCache _thumbCache = VaultThumbnailMemoryCache(
    maxEntries: 180,
  );

  List<VaultItem> _pribadiItems = <VaultItem>[];
  List<VaultItem> _otherItems = <VaultItem>[];
  List<VaultAlbum> _pribadiAlbums = <VaultAlbum>[];
  List<VaultAlbum> _otherAlbums = <VaultAlbum>[];
  final Set<String> _selectedIds = <String>{};

  GalleryMediaFilter _mediaFilter = GalleryMediaFilter.all;
  VaultSortOrder _sortOrder = VaultSortOrder.dateNewest;

  bool _isLoading = true;
  bool _isProcessingBatch = false;
  Object? _loadError;

  AppStrings get _s => AppStrings(widget.services.localeService.language);

  bool get _isAllMediaTab => _tabController.index == _allMediaTabIndex;

  VaultCategory get _currentCategory =>
      _tabController.index == 1 ? VaultCategory.other : VaultCategory.pribadi;

  bool get _isSelectionMode => _selectedIds.isNotEmpty;

  List<VaultItem> _rawItemsForTab(int tabIndex) {
    if (tabIndex == _allMediaTabIndex) {
      return <VaultItem>[..._pribadiItems, ..._otherItems];
    }
    return tabIndex == 1 ? _otherItems : _pribadiItems;
  }

  List<VaultItem> _filteredSortedItemsForTab(int tabIndex) {
    return VaultFilterSortEngine.applyGalleryFilterAndSort(
      _rawItemsForTab(tabIndex),
      filter: _mediaFilter,
      sortOrder: _sortOrder,
    );
  }

  List<VaultAlbum> _albumsForTab(int tabIndex) {
    if (tabIndex == _allMediaTabIndex) {
      return <VaultAlbum>[..._pribadiAlbums, ..._otherAlbums]
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return tabIndex == 1 ? _otherAlbums : _pribadiAlbums;
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(_handleTabChanged);
    widget.services.localeService.addListener(_onLocaleChanged);
    _loadAllItems();
  }

  @override
  void dispose() {
    widget.services.localeService.removeListener(_onLocaleChanged);
    _tabController.removeListener(_handleTabChanged);
    _tabController.dispose();
    _thumbCache.clear();
    super.dispose();
  }

  void _onLocaleChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _handleTabChanged() {
    if (_tabController.indexIsChanging) return;
    if (_selectedIds.isNotEmpty) {
      setState(() {
        _selectedIds.clear();
      });
    } else {
      setState(() {});
    }
  }

  Future<void> _loadAllItems() async {
    setState(() {
      _isLoading = _pribadiItems.isEmpty &&
          _otherItems.isEmpty &&
          _pribadiAlbums.isEmpty &&
          _otherAlbums.isEmpty;
      _loadError = null;
    });

    try {
      final results = await Future.wait<Object>([
        widget.services.vaultStorageService.listItems(VaultCategory.pribadi),
        widget.services.vaultStorageService.listItems(VaultCategory.other),
        widget.services.vaultStorageService.listAlbums(VaultCategory.pribadi),
        widget.services.vaultStorageService.listAlbums(VaultCategory.other),
      ]);
      if (!mounted) return;
      setState(() {
        _pribadiItems = results[0] as List<VaultItem>;
        _otherItems = results[1] as List<VaultItem>;
        _pribadiAlbums = results[2] as List<VaultAlbum>;
        _otherAlbums = results[3] as List<VaultAlbum>;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = e;
      });
    }
  }

  Future<void> _lockVault() async {
    _thumbCache.clear();
    widget.services.autoLockService.markLocked();
    try {
      await widget.services.vaultStorageService.stopAllVideoStreams();
    } catch (_) {
      // Ensure locking always returns to converter decoy even if stop fails.
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ConverterScreen(services: widget.services),
      ),
    );
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(services: widget.services),
      ),
    );
  }

  Future<void> _onFabPressed() async {
    final action = await showVaultAddActionsSheet(
      context,
      showCreateAlbum: true,
      language: widget.services.localeService.language,
    );
    if (!mounted || action == null) return;

    switch (action) {
      case VaultAddAction.importMedia:
        await _onImportPressed();
      case VaultAddAction.backupGalleryAlbum:
        await _onImportPressed(openGalleryAlbumsView: true);
      case VaultAddAction.createAlbum:
        await _createAlbum(_currentCategory);
    }
  }

  // ---------------------------------------------------------------------------
  // Vault Album Management
  // ---------------------------------------------------------------------------

  Future<void> _createAlbum(VaultCategory category) async {
    final name = await showAlbumNameDialog(
      context,
      language: widget.services.localeService.language,
    );
    if (name == null || !mounted) return;

    final created = await widget.services.vaultStorageService.createAlbum(
      name: name,
      category: category,
    );
    if (!mounted) return;
    await _loadAllItems();
    if (!mounted) return;
    _showSnackBar(_s.albumCreatedSuccess(created.name));
  }

  Future<void> _renameAlbum(VaultAlbum album) async {
    final newName = await showAlbumNameDialog(
      context,
      language: widget.services.localeService.language,
      initialName: album.name,
    );
    if (newName == null || !mounted) return;

    final updated = await widget.services.vaultStorageService.renameAlbum(
      album.id,
      newName,
    );
    if (!mounted) return;
    await _loadAllItems();
    if (!mounted) return;
    _showSnackBar(_s.albumRenamedSuccess(updated.name));
  }

  Future<void> _deleteAlbum(VaultAlbum album) async {
    final count = _rawItemsForTab(
      album.category == VaultCategory.other ? 1 : 0,
    ).where((item) => item.albumId == album.id).length;
    final choice = await showDeleteAlbumDialog(
      context,
      album: album,
      itemCount: count,
      language: widget.services.localeService.language,
    );
    if (choice == null || !mounted) return;

    await widget.services.vaultStorageService.deleteAlbum(
      album.id,
      deleteItems: choice == DeleteAlbumChoice.deleteMedia,
    );
    if (!mounted) return;
    await _loadAllItems();
    if (!mounted) return;
    _showSnackBar(_s.albumDeletedSuccess);
  }

  Future<void> _openAlbum(VaultAlbum album) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => VaultAlbumScreen(
          services: widget.services,
          album: album,
          galleryAlbumsLoader: widget.galleryAlbumsLoader,
        ),
      ),
    );
    if (!mounted) return;
    if (changed == true) {
      await _loadAllItems();
    }
  }

  // ---------------------------------------------------------------------------
  // Gallery Media & Album Backup Import Flow
  // ---------------------------------------------------------------------------

  Future<void> _onImportPressed({
    VaultCategory? categoryOverride,
    bool openGalleryAlbumsView = false,
  }) async {
    final VaultCategory targetCategory = categoryOverride ?? _currentCategory;

    if (widget.galleryAlbumsLoader == null) {
      PermissionState permission;
      try {
        permission = await widget.services.autoLockService
            .runWithAutoLockSuppressed(
              () => PhotoManager.requestPermissionExtend(),
            );
      } catch (e) {
        if (!mounted) return;
        _showSnackBar(_s.galleryPermissionError(e));
        return;
      }

      if (!mounted) return;
      if (!permission.hasAccess) {
        await _showPermissionDeniedDialog();
        return;
      }
    }

    final MediaPickerResult? pickerResult = await Navigator.of(context)
        .push<MediaPickerResult>(
          MaterialPageRoute<MediaPickerResult>(
            builder: (_) => MediaPickerScreen(
              targetCategory: targetCategory,
              initialShowAlbumsView: openGalleryAlbumsView,
              language: widget.services.localeService.language,
              albumsLoader: widget.galleryAlbumsLoader,
            ),
          ),
        );

    if (!mounted || pickerResult == null || pickerResult.assets.isEmpty) {
      return;
    }

    await runVaultEncryptedImport(
      context: context,
      services: widget.services,
      selectedAssets: pickerResult.assets,
      targetCategory: targetCategory,
      suggestedAlbumName: pickerResult.suggestedAlbumName,
      onVaultChanged: _loadAllItems,
    );
  }

  Future<void> _showPermissionDeniedDialog() async {
    final s = _s;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.permissionDialogTitle),
        content: Text(s.permissionDialogBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.close),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.primaryBlue,
            ),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await PhotoManager.openSetting();
            },
            child: Text(s.openSettingsButton),
          ),
        ],
      ),
    );
  }

  Future<void> _openItem(VaultItem item, List<VaultItem> tabItems) async {
    if (_isSelectionMode) {
      _toggleSelection(item.id);
      return;
    }

    bool? changed;
    if (item.mediaType == VaultMediaType.image) {
      final List<VaultItem> imageItems = tabItems
          .where((e) => e.mediaType == VaultMediaType.image)
          .toList();
      final int initialIndex = imageItems.indexWhere((e) => e.id == item.id);
      if (initialIndex < 0) return;

      changed = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => PhotoViewerScreen(
            services: widget.services,
            items: imageItems,
            initialIndex: initialIndex,
          ),
        ),
      );
    } else {
      changed = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => VideoViewerScreen(
            services: widget.services,
            item: item,
          ),
        ),
      );
    }

    if (!mounted) return;
    if (changed == true) {
      _thumbCache.remove(item.id);
      await _loadAllItems();
    }
  }

  Future<void> _showItemActions(VaultItem item) async {
    if (_isSelectionMode) {
      _toggleSelection(item.id);
      return;
    }

    final VaultItemAction? action = await showVaultItemActionsSheet(
      context,
      item,
      showSelectMultiple: true,
      language: widget.services.localeService.language,
    );
    if (!mounted || action == null) return;

    switch (action) {
      case VaultItemAction.exportToGallery:
        await _exportSingleItem(item);
      case VaultItemAction.moveCategory:
        await _moveSingleItem(item);
      case VaultItemAction.moveToAlbum:
        await _moveItemsToAlbum(<VaultItem>[item]);
      case VaultItemAction.deletePermanently:
        await _deleteSingleItem(item);
      case VaultItemAction.selectMultiple:
        setState(() {
          _selectedIds.add(item.id);
        });
    }
  }

  Future<void> _moveItemsToAlbum(List<VaultItem> targets) async {
    if (targets.isEmpty) return;
    final allAlbums = await widget.services.vaultStorageService.listAllAlbums();
    if (!mounted) return;

    final String? sharedAlbumId = targets.length == 1
        ? targets.first.albumId
        : (targets.every((e) => e.albumId == targets.first.albumId)
            ? targets.first.albumId
            : null);

    final selection = await showChooseVaultAlbumSheet(
      context,
      albums: allAlbums,
      currentAlbumId: sharedAlbumId,
      language: widget.services.localeService.language,
      onCreateNewAlbum: () async {
        final name = await showAlbumNameDialog(
          context,
          language: widget.services.localeService.language,
        );
        if (name == null) return null;
        return widget.services.vaultStorageService.createAlbum(
          name: name,
          category: _currentCategory,
        );
      },
    );
    if (selection == null || !mounted) return;

    setState(() => _isProcessingBatch = true);
    var success = 0;
    for (final item in targets) {
      try {
        await widget.services.vaultStorageService.moveItemToAlbum(
          item,
          selection.album?.id,
        );
        success++;
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _isProcessingBatch = false;
      _selectedIds.clear();
    });
    await _loadAllItems();
    if (!mounted) return;

    if (selection.album == null) {
      _showSnackBar(
        targets.length == 1
            ? _s.removedFromAlbumSuccess
            : _s.batchRemovedFromAlbumResult(success, targets.length),
      );
    } else {
      _showSnackBar(
        targets.length == 1
            ? _s.movedToAlbumSuccess(selection.album!.name)
            : _s.batchMovedToAlbumResult(
                success,
                targets.length,
                selection.album!.name,
              ),
      );
    }
  }

  void _toggleSelection(String itemId) {
    setState(() {
      if (_selectedIds.contains(itemId)) {
        _selectedIds.remove(itemId);
      } else {
        _selectedIds.add(itemId);
      }
    });
  }

  void _toggleSelectAll() {
    final List<VaultItem> currentItems = _filteredSortedItemsForTab(
      _tabController.index,
    );
    setState(() {
      if (_selectedIds.length == currentItems.length) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(currentItems.map((e) => e.id));
      }
    });
  }

  List<VaultItem> _selectedItemsInActiveTab() {
    return _filteredSortedItemsForTab(
      _tabController.index,
    ).where((item) => _selectedIds.contains(item.id)).toList();
  }

  Future<void> _exportSingleItem(VaultItem item) async {
    try {
      await widget.services.vaultStorageService.exportItemToGallery(item);
      if (!mounted) return;
      final String folder = exportDestinationFolder(item);
      _showSnackBar(_s.exportedToFolder(folder));
    } catch (e) {
      if (!mounted) return;
      _showSnackBar(_s.exportFailed(e));
    }
  }

  Future<void> _moveSingleItem(VaultItem item) async {
    final VaultCategory target = oppositeVaultCategory(item.category);
    try {
      await widget.services.vaultStorageService.moveItem(item, target);
      if (!mounted) return;
      _thumbCache.remove(item.id);
      await _loadAllItems();
      if (!mounted) return;
      _showSnackBar(_s.movedToCategory(target));
    } catch (e) {
      if (!mounted) return;
      _showSnackBar(_s.moveFailed(e));
    }
  }

  Future<void> _deleteSingleItem(VaultItem item) async {
    final bool confirmed = await showDeleteConfirmationDialog(
      context,
      count: 1,
      itemName: item.originalName,
      language: widget.services.localeService.language,
    );
    if (!confirmed || !mounted) return;

    try {
      await widget.services.vaultStorageService.deleteItemPermanently(item);
      if (!mounted) return;
      _thumbCache.remove(item.id);
      await _loadAllItems();
      if (!mounted) return;
      _showSnackBar(_s.itemDeletedPermanently);
    } catch (e) {
      if (!mounted) return;
      _showSnackBar(_s.deleteFailed(e));
    }
  }

  Future<void> _exportSelectedBatch() async {
    final List<VaultItem> selected = _selectedItemsInActiveTab();
    if (selected.isEmpty || _isProcessingBatch) return;
    setState(() => _isProcessingBatch = true);

    int success = 0;
    bool hasImage = false;
    bool hasVideo = false;
    for (final VaultItem item in selected) {
      try {
        await widget.services.vaultStorageService.exportItemToGallery(item);
        success += 1;
        if (item.mediaType == VaultMediaType.video) {
          hasVideo = true;
        } else {
          hasImage = true;
        }
      } catch (_) {
        // Continue exporting remaining items.
      }
    }

    if (!mounted) return;
    setState(() {
      _isProcessingBatch = false;
      _selectedIds.clear();
    });

    final String dest = (hasImage && hasVideo)
        ? 'Pictures/Restored & Movies/Restored'
        : hasVideo
        ? 'Movies/Restored'
        : 'Pictures/Restored';
    _showSnackBar(_s.batchExportedResult(success, selected.length, dest));
  }

  Future<void> _moveSelectedBatch() async {
    final List<VaultItem> selected = _selectedItemsInActiveTab();
    if (selected.isEmpty || _isProcessingBatch) return;
    final VaultCategory target = oppositeVaultCategory(_currentCategory);
    setState(() => _isProcessingBatch = true);

    int success = 0;
    for (final VaultItem item in selected) {
      try {
        await widget.services.vaultStorageService.moveItem(item, target);
        _thumbCache.remove(item.id);
        success += 1;
      } catch (_) {
        // Continue moving remaining items.
      }
    }

    if (!mounted) return;
    setState(() {
      _isProcessingBatch = false;
      _selectedIds.clear();
    });
    await _loadAllItems();
    if (!mounted) return;
    _showSnackBar(_s.batchMovedResult(success, selected.length, target));
  }

  Future<void> _deleteSelectedBatch() async {
    final List<VaultItem> selected = _selectedItemsInActiveTab();
    if (selected.isEmpty || _isProcessingBatch) return;

    final bool confirmed = await showDeleteConfirmationDialog(
      context,
      count: selected.length,
      language: widget.services.localeService.language,
    );
    if (!confirmed || !mounted) return;

    setState(() => _isProcessingBatch = true);
    int success = 0;
    for (final VaultItem item in selected) {
      try {
        await widget.services.vaultStorageService.deleteItemPermanently(item);
        _thumbCache.remove(item.id);
        success += 1;
      } catch (_) {
        // Continue deleting remaining items.
      }
    }

    if (!mounted) return;
    setState(() {
      _isProcessingBatch = false;
      _selectedIds.clear();
    });
    await _loadAllItems();
    if (!mounted) return;
    _showSnackBar(_s.batchDeletedResult(success, selected.length));
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final VaultCategory targetCategory = oppositeVaultCategory(
      _currentCategory,
    );
    final currentTabItems = _filteredSortedItemsForTab(_tabController.index);
    final allSelected =
        currentTabItems.isNotEmpty &&
        _selectedIds.length == currentTabItems.length;
    final canPop = Navigator.of(context).canPop();

    return Scaffold(
      backgroundColor: const Color(0xFF0E1624),
      appBar: _isSelectionMode
          ? AppBar(
              backgroundColor: const Color(0xFF102A4C),
              foregroundColor: Colors.white,
              leading: IconButton(
                key: const Key('vault_deselect_all_button'),
                icon: const Icon(Icons.close),
                tooltip: s.deselectAllButton,
                onPressed: () => setState(() => _selectedIds.clear()),
              ),
              title: Text(s.selectedCountTitle(_selectedIds.length)),
              actions: [
                IconButton(
                  key: const Key('vault_select_all_button'),
                  icon: Icon(
                    allSelected
                        ? Icons.deselect_rounded
                        : Icons.select_all_rounded,
                  ),
                  tooltip:
                      allSelected ? s.deselectAllButton : s.selectAllButton,
                  onPressed: _isProcessingBatch ? null : _toggleSelectAll,
                ),
                IconButton(
                  icon: const Icon(Icons.photo_album_outlined),
                  tooltip: s.moveToAlbumAction,
                  onPressed: _isProcessingBatch
                      ? null
                      : () => _moveItemsToAlbum(_selectedItemsInActiveTab()),
                ),
                IconButton(
                  icon: const Icon(Icons.restore_rounded),
                  tooltip: s.restoreToGalleryAction,
                  onPressed: _isProcessingBatch ? null : _exportSelectedBatch,
                ),
                if (!_isAllMediaTab)
                  IconButton(
                    icon: const Icon(Icons.drive_file_move_outline),
                    tooltip: s.moveToCategoryAction(targetCategory),
                    onPressed: _isProcessingBatch ? null : _moveSelectedBatch,
                  ),
                IconButton(
                  icon: const Icon(Icons.delete_forever_rounded),
                  tooltip: s.deletePermanentButton,
                  onPressed: _isProcessingBatch ? null : _deleteSelectedBatch,
                ),
              ],
            )
          : AppBar(
              automaticallyImplyLeading: canPop,
              backgroundColor: AppTheme.primaryBlue,
              foregroundColor: Colors.white,
              elevation: 0,
              title: Row(
                children: [
                  if (!canPop) ...[
                    const Icon(Icons.shield_outlined, size: 22),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Text(
                      s.vaultTitle,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              actions: [
                IconButton(
                  icon: const Icon(Icons.lock_outline),
                  tooltip: s.quickLockTooltip,
                  onPressed: _lockVault,
                ),
                IconButton(
                  icon: const Icon(Icons.settings),
                  tooltip: s.settingsTooltip,
                  onPressed: _openSettings,
                ),
              ],
              bottom: TabBar(
                controller: _tabController,
                indicatorColor: Colors.white,
                indicatorWeight: 3,
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white70,
                labelStyle: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
                tabs: [
                  Tab(
                    icon: const Icon(Icons.person_outline_rounded, size: 20),
                    text: s.tabPribadi,
                  ),
                  Tab(
                    icon: const Icon(Icons.folder_outlined, size: 20),
                    text: s.tabOther,
                  ),
                  Tab(
                    key: const Key('all_media_tab'),
                    icon: const Icon(Icons.perm_media_outlined, size: 20),
                    text: s.tabAllMedia,
                  ),
                ],
              ),
            ),
      body: Stack(
        children: [
          Column(
            children: [
              VaultFilterSortBar<GalleryMediaFilter>(
                language: widget.services.localeService.language,
                sortOrder: _sortOrder,
                onSortChanged: (o) => setState(() => _sortOrder = o),
                sortButtonKey: const Key('gallery_sort_button'),
                selectedFilter: _mediaFilter,
                onFilterChanged: (f) => setState(() => _mediaFilter = f),
                filterOptions: <FilterChipOption<GalleryMediaFilter>>[
                  FilterChipOption(
                    value: GalleryMediaFilter.all,
                    label: s.filterAll,
                    chipKey: const Key('gallery_filter_all'),
                  ),
                  FilterChipOption(
                    value: GalleryMediaFilter.photos,
                    label: s.filterPhotos,
                    chipKey: const Key('gallery_filter_photos'),
                  ),
                  FilterChipOption(
                    value: GalleryMediaFilter.videos,
                    label: s.filterVideos,
                    chipKey: const Key('gallery_filter_videos'),
                  ),
                ],
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildMediaTabContent(0, VaultCategory.pribadi),
                    _buildMediaTabContent(1, VaultCategory.other),
                    _buildMediaTabContent(_allMediaTabIndex, null),
                  ],
                ),
              ),
            ],
          ),
          if (_isProcessingBatch)
            const Positioned.fill(
              child: ColoredBox(
                color: Colors.black54,
                child: Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
              ),
            ),
        ],
      ),
      floatingActionButton: _isSelectionMode
          ? null
          : FloatingActionButton(
              key: const Key('vault_fab'),
              backgroundColor: AppTheme.primaryBlue,
              foregroundColor: Colors.white,
              tooltip: s.importMediaTooltip,
              onPressed: _onFabPressed,
              child: const Icon(Icons.add),
            ),
    );
  }

  Widget _buildMediaTabContent(int tabIndex, VaultCategory? category) {
    final s = _s;
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    if (_loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline,
                color: Colors.redAccent,
                size: 48,
              ),
              const SizedBox(height: 12),
              Text(
                s.vaultLoadError(_loadError!),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
                ),
                onPressed: _loadAllItems,
                icon: const Icon(Icons.refresh),
                label: Text(s.reloadButton),
              ),
            ],
          ),
        ),
      );
    }
    return _buildCategoryGrid(tabIndex, category);
  }

  Widget _buildCategoryGrid(int tabIndex, VaultCategory? category) {
    final s = _s;
    final rawItems = _rawItemsForTab(tabIndex);
    final items = _filteredSortedItemsForTab(tabIndex);
    final albums = _albumsForTab(tabIndex);

    final albumStrip = VaultAlbumsStrip(
      albums: albums,
      allCategoryItems: rawItems,
      thumbnailCache: _thumbCache,
      loadThumbnail: widget.services.vaultStorageService.readThumbnailBytes,
      language: widget.services.localeService.language,
      onOpenAlbum: _openAlbum,
      onRenameAlbum: _renameAlbum,
      onDeleteAlbum: _deleteAlbum,
    );

    if (items.isEmpty) {
      final emptyMessage = rawItems.isNotEmpty
          ? s.filterNoMatches
          : (category != null
                ? s.vaultEmptyPrompt(category)
                : s.allMediaEmptyPrompt);
      return Column(
        children: [
          albumStrip,
          Expanded(
            child: RefreshIndicator(
              onRefresh: _loadAllItems,
              color: AppTheme.primaryBlue,
              child: LayoutBuilder(
                builder: (context, constraints) => SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight,
                    ),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 84,
                              height: 84,
                              decoration: BoxDecoration(
                                color: AppTheme.primaryBlue.withValues(
                                  alpha: 0.16,
                                ),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                category == VaultCategory.pribadi
                                    ? Icons.lock_person_outlined
                                    : category == VaultCategory.other
                                    ? Icons.folder_special_outlined
                                    : Icons.perm_media_outlined,
                                color: const Color(0xFF64B5F6),
                                size: 40,
                              ),
                            ),
                            const SizedBox(height: 20),
                            Text(
                              emptyMessage,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 15,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    return RefreshIndicator(
      onRefresh: _loadAllItems,
      color: AppTheme.primaryBlue,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(child: albumStrip),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 88),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
                childAspectRatio: 1,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final VaultItem item = items[index];
                  final bool selected = _selectedIds.contains(item.id);
                  final keyPrefix = category?.folderName ?? 'all';
                  return VaultMediaTile(
                    key: ValueKey<String>('${keyPrefix}_${item.id}'),
                    item: item,
                    thumbnailCache: _thumbCache,
                    loadThumbnail:
                        widget.services.vaultStorageService.readThumbnailBytes,
                    isSelectionMode: _isSelectionMode,
                    isSelected: selected,
                    onTap: () => _openItem(item, items),
                    onLongPress: () => _showItemActions(item),
                    onMorePressed: () => _showItemActions(item),
                  );
                },
                childCount: items.length,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
