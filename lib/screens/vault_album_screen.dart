import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_filter_sort.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/screens/media_picker_screen.dart';
import 'package:kurs_converter/screens/photo_viewer_screen.dart';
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

/// Dedicated view for a single custom [VaultAlbum], supporting direct import,
/// gallery album backup, Select All / Deselect All batch management, rename,
/// and deletion.
class VaultAlbumScreen extends StatefulWidget {
  const VaultAlbumScreen({
    super.key,
    required this.services,
    required this.album,
    this.galleryAlbumsLoader,
  });

  final AppServices services;
  final VaultAlbum album;
  final GalleryAlbumsLoader? galleryAlbumsLoader;

  @override
  State<VaultAlbumScreen> createState() => _VaultAlbumScreenState();
}

class _VaultAlbumScreenState extends State<VaultAlbumScreen> {
  final VaultThumbnailMemoryCache _thumbCache = VaultThumbnailMemoryCache(
    maxEntries: 120,
  );

  late VaultAlbum _album;
  List<VaultItem> _items = <VaultItem>[];
  final Set<String> _selectedIds = <String>{};

  GalleryMediaFilter _mediaFilter = GalleryMediaFilter.all;
  VaultSortOrder _sortOrder = VaultSortOrder.dateNewest;

  bool _isLoading = true;
  bool _isProcessingBatch = false;
  bool _hasChanges = false;

  AppStrings get _s => AppStrings(widget.services.localeService.language);
  bool get _isSelectionMode => _selectedIds.isNotEmpty;

  List<VaultItem> get _visibleItems =>
      VaultFilterSortEngine.applyGalleryFilterAndSort(
        _items,
        filter: _mediaFilter,
        sortOrder: _sortOrder,
      );

  @override
  void initState() {
    super.initState();
    _album = widget.album;
    widget.services.localeService.addListener(_onLocaleChanged);
    _loadAlbumItems();
  }

  @override
  void dispose() {
    widget.services.localeService.removeListener(_onLocaleChanged);
    _thumbCache.clear();
    super.dispose();
  }

  void _onLocaleChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadAlbumItems() async {
    setState(() => _isLoading = _items.isEmpty);
    try {
      final items = await widget.services.vaultStorageService.listItemsInAlbum(
        _album.id,
      );
      if (!mounted) return;
      setState(() {
        _items = items;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  void _closeScreen() {
    Navigator.of(context).pop<bool>(_hasChanges);
  }

  Future<void> _renameAlbum() async {
    final newName = await showAlbumNameDialog(
      context,
      language: widget.services.localeService.language,
      initialName: _album.name,
    );
    if (newName == null || !mounted) return;

    final updated = await widget.services.vaultStorageService.renameAlbum(
      _album.id,
      newName,
    );
    if (!mounted) return;
    _hasChanges = true;
    setState(() => _album = updated);
    _showSnack(_s.albumRenamedSuccess(updated.name));
  }

  Future<void> _deleteAlbum() async {
    final choice = await showDeleteAlbumDialog(
      context,
      album: _album,
      itemCount: _items.length,
      language: widget.services.localeService.language,
    );
    if (choice == null || !mounted) return;

    await widget.services.vaultStorageService.deleteAlbum(
      _album.id,
      deleteItems: choice == DeleteAlbumChoice.deleteMedia,
    );
    if (!mounted) return;
    Navigator.of(context).pop<bool>(true);
  }

  Future<void> _onFabPressed() async {
    final action = await showVaultAddActionsSheet(
      context,
      showCreateAlbum: false,
      language: widget.services.localeService.language,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case VaultAddAction.importMedia:
        await _onImportPressed();
      case VaultAddAction.backupGalleryAlbum:
        await _onImportPressed(openGalleryAlbumsView: true);
      case VaultAddAction.createAlbum:
        break;
    }
  }

  Future<void> _onImportPressed({bool openGalleryAlbumsView = false}) async {
    if (widget.galleryAlbumsLoader == null) {
      PermissionState permission;
      try {
        permission = await widget.services.autoLockService
            .runWithAutoLockSuppressed(
              () => PhotoManager.requestPermissionExtend(),
            );
      } catch (e) {
        if (!mounted) return;
        _showSnack(_s.galleryPermissionError(e));
        return;
      }

      if (!mounted) return;
      if (!permission.hasAccess) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(_s.permissionDialogTitle),
            content: Text(_s.permissionDialogBody),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(_s.close),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
                ),
                onPressed: () async {
                  Navigator.of(ctx).pop();
                  await PhotoManager.openSetting();
                },
                child: Text(_s.openSettingsButton),
              ),
            ],
          ),
        );
        return;
      }
    }

    final result = await Navigator.of(context).push<MediaPickerResult>(
      MaterialPageRoute<MediaPickerResult>(
        builder: (_) => MediaPickerScreen(
          targetCategory: _album.category,
          targetVaultAlbumName: _album.name,
          initialShowAlbumsView: openGalleryAlbumsView,
          language: widget.services.localeService.language,
          albumsLoader: widget.galleryAlbumsLoader,
        ),
      ),
    );

    if (!mounted || result == null || result.assets.isEmpty) return;

    final changed = await runVaultEncryptedImport(
      context: context,
      services: widget.services,
      selectedAssets: result.assets,
      targetCategory: _album.category,
      targetAlbum: _album,
      onVaultChanged: _loadAlbumItems,
    );
    if (changed) {
      _hasChanges = true;
    }
  }

  Future<void> _openItem(VaultItem item) async {
    if (_isSelectionMode) {
      _toggleSelection(item.id);
      return;
    }

    bool? changed;
    if (item.mediaType == VaultMediaType.image) {
      final imageItems = _items
          .where((e) => e.mediaType == VaultMediaType.image)
          .toList(growable: false);
      final idx = imageItems.indexWhere((e) => e.id == item.id);
      if (idx < 0) return;

      changed = await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => PhotoViewerScreen(
            services: widget.services,
            items: imageItems,
            initialIndex: idx,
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
      _hasChanges = true;
      _thumbCache.remove(item.id);
      await _loadAlbumItems();
    }
  }

  Future<void> _showItemActions(VaultItem item) async {
    if (_isSelectionMode) {
      _toggleSelection(item.id);
      return;
    }
    final action = await showVaultItemActionsSheet(
      context,
      item,
      showSelectMultiple: true,
      language: widget.services.localeService.language,
    );
    if (!mounted || action == null) return;

    switch (action) {
      case VaultItemAction.exportToGallery:
        try {
          await widget.services.vaultStorageService.exportItemToGallery(item);
          if (!mounted) return;
          _showSnack(_s.exportedToFolder(exportDestinationFolder(item)));
        } catch (e) {
          if (!mounted) return;
          _showSnack(_s.exportFailed(e));
        }
      case VaultItemAction.moveCategory:
        final target = oppositeVaultCategory(item.category);
        await widget.services.vaultStorageService.moveItem(item, target);
        if (!mounted) return;
        _hasChanges = true;
        _thumbCache.remove(item.id);
        await _loadAlbumItems();
        if (!mounted) return;
        _showSnack(_s.movedToCategory(target));
      case VaultItemAction.moveToAlbum:
        await _moveItemsToAlbum(<VaultItem>[item]);
      case VaultItemAction.deletePermanently:
        final confirmed = await showDeleteConfirmationDialog(
          context,
          count: 1,
          itemName: item.originalName,
          language: widget.services.localeService.language,
        );
        if (!confirmed || !mounted) return;
        await widget.services.vaultStorageService.deleteItemPermanently(item);
        if (!mounted) return;
        _hasChanges = true;
        _thumbCache.remove(item.id);
        await _loadAlbumItems();
        if (!mounted) return;
        _showSnack(_s.itemDeletedPermanently);
      case VaultItemAction.selectMultiple:
        setState(() => _selectedIds.add(item.id));
    }
  }

  Future<void> _moveItemsToAlbum(List<VaultItem> targets) async {
    final allAlbums = await widget.services.vaultStorageService.listAllAlbums();
    if (!mounted) return;

    final selection = await showChooseVaultAlbumSheet(
      context,
      albums: allAlbums,
      currentAlbumId: _album.id,
      language: widget.services.localeService.language,
      onCreateNewAlbum: () async {
        final name = await showAlbumNameDialog(
          context,
          language: widget.services.localeService.language,
        );
        if (name == null) return null;
        return widget.services.vaultStorageService.createAlbum(
          name: name,
          category: _album.category,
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
    _hasChanges = true;
    setState(() {
      _isProcessingBatch = false;
      _selectedIds.clear();
    });
    await _loadAlbumItems();
    if (!mounted) return;

    if (selection.album == null) {
      _showSnack(
        targets.length == 1
            ? _s.removedFromAlbumSuccess
            : _s.batchRemovedFromAlbumResult(success, targets.length),
      );
    } else {
      _showSnack(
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

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _selectAll() {
    setState(() {
      _selectedIds
        ..clear()
        ..addAll(_items.map((e) => e.id));
    });
  }

  void _deselectAll() {
    setState(() => _selectedIds.clear());
  }

  List<VaultItem> get _selectedItems =>
      _items.where((item) => _selectedIds.contains(item.id)).toList();

  Future<void> _exportSelectedBatch() async {
    final selected = _selectedItems;
    if (selected.isEmpty || _isProcessingBatch) return;
    setState(() => _isProcessingBatch = true);

    var success = 0;
    var hasImage = false;
    var hasVideo = false;
    for (final item in selected) {
      try {
        await widget.services.vaultStorageService.exportItemToGallery(item);
        success++;
        if (item.isVideo) {
          hasVideo = true;
        } else {
          hasImage = true;
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _isProcessingBatch = false;
      _selectedIds.clear();
    });

    final dest = (hasImage && hasVideo)
        ? 'Pictures/Restored & Movies/Restored'
        : hasVideo
        ? 'Movies/Restored'
        : 'Pictures/Restored';
    _showSnack(_s.batchExportedResult(success, selected.length, dest));
  }

  Future<void> _deleteSelectedBatch() async {
    final selected = _selectedItems;
    if (selected.isEmpty || _isProcessingBatch) return;

    final confirmed = await showDeleteConfirmationDialog(
      context,
      count: selected.length,
      language: widget.services.localeService.language,
    );
    if (!confirmed || !mounted) return;

    setState(() => _isProcessingBatch = true);
    var success = 0;
    for (final item in selected) {
      try {
        await widget.services.vaultStorageService.deleteItemPermanently(item);
        _thumbCache.remove(item.id);
        success++;
      } catch (_) {}
    }

    if (!mounted) return;
    _hasChanges = true;
    setState(() {
      _isProcessingBatch = false;
      _selectedIds.clear();
    });
    await _loadAlbumItems();
    if (!mounted) return;
    _showSnack(_s.batchDeletedResult(success, selected.length));
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final allSelected =
        _items.isNotEmpty && _selectedIds.length == _items.length;

    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (_isSelectionMode) {
            _deselectAll();
          } else {
            _closeScreen();
          }
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0E1624),
        appBar: _isSelectionMode
            ? AppBar(
                backgroundColor: const Color(0xFF102A4C),
                foregroundColor: Colors.white,
                leading: IconButton(
                  key: const Key('album_deselect_all_button'),
                  icon: const Icon(Icons.close),
                  tooltip: s.deselectAllButton,
                  onPressed: _deselectAll,
                ),
                title: Text(s.selectedCountTitle(_selectedIds.length)),
                actions: [
                  IconButton(
                    key: const Key('album_select_all_button'),
                    icon: Icon(
                      allSelected
                          ? Icons.deselect_rounded
                          : Icons.select_all_rounded,
                    ),
                    tooltip:
                        allSelected ? s.deselectAllButton : s.selectAllButton,
                    onPressed: _isProcessingBatch
                        ? null
                        : (allSelected ? _deselectAll : _selectAll),
                  ),
                  IconButton(
                    icon: const Icon(Icons.photo_album_outlined),
                    tooltip: s.moveToAlbumAction,
                    onPressed: _isProcessingBatch
                        ? null
                        : () => _moveItemsToAlbum(_selectedItems),
                  ),
                  IconButton(
                    icon: const Icon(Icons.restore_rounded),
                    tooltip: s.restoreToGalleryAction,
                    onPressed: _isProcessingBatch ? null : _exportSelectedBatch,
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_forever_rounded),
                    tooltip: s.deletePermanentButton,
                    onPressed: _isProcessingBatch ? null : _deleteSelectedBatch,
                  ),
                ],
              )
            : AppBar(
                backgroundColor: AppTheme.primaryBlue,
                foregroundColor: Colors.white,
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back),
                  tooltip: s.backTooltip,
                  onPressed: _closeScreen,
                ),
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _album.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 17,
                      ),
                    ),
                    Text(
                      '${s.categoryLabel(_album.category)} • ${s.albumItemCount(_items.length)}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
                actions: [
                  PopupMenuButton<String>(
                    key: const Key('album_detail_menu'),
                    icon: const Icon(Icons.more_vert_rounded),
                    color: const Color(0xFF1A2942),
                    onSelected: (value) {
                      if (value == 'rename') {
                        _renameAlbum();
                      } else if (value == 'delete') {
                        _deleteAlbum();
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem<String>(
                        value: 'rename',
                        child: Row(
                          children: [
                            const Icon(
                              Icons.edit_outlined,
                              size: 18,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              s.renameAction,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem<String>(
                        value: 'delete',
                        child: Row(
                          children: [
                            const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: Colors.redAccent,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              s.deleteAlbumAction,
                              style: const TextStyle(color: Colors.redAccent),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
        body: Stack(
          children: [
            Column(
              children: [
                VaultFilterSortBar<GalleryMediaFilter>(
                  language: widget.services.localeService.language,
                  sortOrder: _sortOrder,
                  onSortChanged: (o) => setState(() => _sortOrder = o),
                  sortButtonKey: const Key('album_sort_button'),
                  selectedFilter: _mediaFilter,
                  onFilterChanged: (f) => setState(() => _mediaFilter = f),
                  filterOptions: <FilterChipOption<GalleryMediaFilter>>[
                    FilterChipOption(
                      value: GalleryMediaFilter.all,
                      label: s.filterAll,
                    ),
                    FilterChipOption(
                      value: GalleryMediaFilter.photos,
                      label: s.filterPhotos,
                    ),
                    FilterChipOption(
                      value: GalleryMediaFilter.videos,
                      label: s.filterVideos,
                    ),
                  ],
                ),
                Expanded(
                  child: _isLoading
                      ? const Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        )
                      : _visibleItems.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 32),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 80,
                                  height: 80,
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryBlue.withValues(
                                      alpha: 0.16,
                                    ),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.photo_album_outlined,
                                    color: Color(0xFF64B5F6),
                                    size: 38,
                                  ),
                                ),
                                const SizedBox(height: 18),
                                Text(
                                  _items.isEmpty
                                      ? s.albumEmptyPrompt
                                      : s.filterNoMatches,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 14.5,
                                    height: 1.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _loadAlbumItems,
                          color: AppTheme.primaryBlue,
                          child: GridView.builder(
                            padding: const EdgeInsets.fromLTRB(8, 10, 8, 88),
                            physics: const AlwaysScrollableScrollPhysics(),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  crossAxisSpacing: 6,
                                  mainAxisSpacing: 6,
                                  childAspectRatio: 1,
                                ),
                            itemCount: _visibleItems.length,
                            itemBuilder: (context, index) {
                              final item = _visibleItems[index];
                              return VaultMediaTile(
                                key: ValueKey<String>(
                                  'album_${_album.id}_${item.id}',
                                ),
                                item: item,
                                thumbnailCache: _thumbCache,
                                loadThumbnail: widget
                                    .services
                                    .vaultStorageService
                                    .readThumbnailBytes,
                                isSelectionMode: _isSelectionMode,
                                isSelected: _selectedIds.contains(item.id),
                                onTap: () => _openItem(item),
                                onLongPress: () => _showItemActions(item),
                                onMorePressed: () => _showItemActions(item),
                              );
                            },
                          ),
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
                key: const Key('album_fab'),
                backgroundColor: AppTheme.primaryBlue,
                foregroundColor: Colors.white,
                tooltip: s.importMediaTooltip,
                onPressed: _onFabPressed,
                child: const Icon(Icons.add),
              ),
      ),
    );
  }
}
