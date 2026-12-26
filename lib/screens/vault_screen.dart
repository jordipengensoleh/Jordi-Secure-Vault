import 'dart:async';

import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/hidden_app_item.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/screens/app_picker_screen.dart';
import 'package:kurs_converter/screens/converter_screen.dart';
import 'package:kurs_converter/screens/media_picker_screen.dart';
import 'package:kurs_converter/screens/photo_viewer_screen.dart';
import 'package:kurs_converter/screens/settings_screen.dart';
import 'package:kurs_converter/screens/video_viewer_screen.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:kurs_converter/widgets/hidden_apps_tab.dart';
import 'package:kurs_converter/widgets/vault_item_actions_sheet.dart';
import 'package:kurs_converter/widgets/vault_media_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

/// Main encrypted vault screen with three tabs:
/// `Pribadi`/`Personal`, `Other`, and `Aplikasi`/`Hidden Apps`.
class VaultScreen extends StatefulWidget {
  const VaultScreen({
    super.key,
    required this.services,
  });

  final AppServices services;

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen>
    with SingleTickerProviderStateMixin {
  static const int _hiddenAppsTabIndex = 2;

  late final TabController _tabController;
  final VaultThumbnailMemoryCache _thumbCache = VaultThumbnailMemoryCache(
    maxEntries: 180,
  );

  List<VaultItem> _pribadiItems = <VaultItem>[];
  List<VaultItem> _otherItems = <VaultItem>[];
  final Set<String> _selectedIds = <String>{};

  bool _isLoading = true;
  bool _isProcessingBatch = false;
  Object? _loadError;

  AppStrings get _s => AppStrings(widget.services.localeService.language);

  bool get _isHiddenAppsTab => _tabController.index == _hiddenAppsTabIndex;

  VaultCategory get _currentCategory =>
      _tabController.index == 1 ? VaultCategory.other : VaultCategory.pribadi;

  bool get _isSelectionMode => !_isHiddenAppsTab && _selectedIds.isNotEmpty;

  List<VaultItem> _itemsFor(VaultCategory category) {
    return category == VaultCategory.pribadi ? _pribadiItems : _otherItems;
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
      _isLoading = _pribadiItems.isEmpty && _otherItems.isEmpty;
      _loadError = null;
    });

    try {
      final List<List<VaultItem>> results = await Future.wait<List<VaultItem>>([
        widget.services.vaultStorageService.listItems(VaultCategory.pribadi),
        widget.services.vaultStorageService.listItems(VaultCategory.other),
      ]);
      if (!mounted) return;
      setState(() {
        _pribadiItems = results[0];
        _otherItems = results[1];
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
    if (_isHiddenAppsTab) {
      await _onAddHiddenAppsPressed();
    } else {
      await _onImportPressed();
    }
  }

  Future<void> _onAddHiddenAppsPressed() async {
    final selectedApps = await Navigator.of(context)
        .push<List<InstalledAppInfo>>(
          MaterialPageRoute<List<InstalledAppInfo>>(
            builder: (_) => AppPickerScreen(services: widget.services),
          ),
        );

    if (!mounted || selectedApps == null || selectedApps.isEmpty) {
      return;
    }

    final result = await widget.services.hiddenAppsService.addApps(
      selectedApps,
    );
    if (!mounted) return;

    if (result.systemHiddenCount > 0) {
      _showSnackBar(_s.appHiddenBatchSuccess(result.systemHiddenCount));
    } else if (result.addedCount > 0 || selectedApps.isNotEmpty) {
      _showSnackBar(
        _s.appAddedToListOnly(
          result.addedCount > 0 ? result.addedCount : selectedApps.length,
        ),
      );
    }
  }

  Future<void> _onImportPressed() async {
    final VaultCategory targetCategory = _currentCategory;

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

    final List<AssetEntity>? selectedAssets = await Navigator.of(context)
        .push<List<AssetEntity>>(
          MaterialPageRoute<List<AssetEntity>>(
            builder: (_) => MediaPickerScreen(
              targetCategory: targetCategory,
              language: widget.services.localeService.language,
            ),
          ),
        );

    if (!mounted || selectedAssets == null || selectedAssets.isEmpty) {
      return;
    }

    await _runImportFlow(selectedAssets, targetCategory);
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

  Future<void> _runImportFlow(
    List<AssetEntity> assets,
    VaultCategory targetCategory,
  ) async {
    final s = _s;
    final ValueNotifier<({int done, int total})> progressNotifier =
        ValueNotifier<({int done, int total})>((done: 0, total: assets.length));

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text(s.importingMediaTitle),
          content: ValueListenableBuilder<({int done, int total})>(
            valueListenable: progressNotifier,
            builder: (context, progress, _) {
              final double? value = progress.total > 0
                  ? (progress.done / progress.total).clamp(0.0, 1.0)
                  : null;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.encryptingProgressDetail(progress.done, progress.total),
                  ),
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                    value: value,
                    color: AppTheme.primaryBlue,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );

    ImportResult? result;
    Object? importError;
    try {
      result = await widget.services.vaultStorageService.importAssets(
        assets: assets,
        category: targetCategory,
        onProgress: (int done, int total) {
          progressNotifier.value = (done: done, total: total);
        },
      );
    } catch (e) {
      importError = e;
    } finally {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      progressNotifier.dispose();
    }

    if (!mounted) return;

    if (importError != null || result == null) {
      _showSnackBar(_s.importErrorDetail(importError ?? ''));
      return;
    }

    await _loadAllItems();
    if (!mounted) return;

    final int importedCount = result.importedItems.length;
    if (importedCount == 0) {
      _showSnackBar(_s.noFilesImported);
      return;
    }

    if (result.failedCount > 0) {
      _showSnackBar(
        _s.importedWithFailures(
          importedCount,
          targetCategory,
          result.failedCount,
        ),
      );
    } else {
      _showSnackBar(_s.importedToCategory(importedCount, targetCategory));
    }

    if (result.sourceAssetIds.isNotEmpty) {
      final bool shouldDeleteOriginals = await showDeleteOriginalAssetsDialog(
        context,
        count: result.sourceAssetIds.length,
        language: widget.services.localeService.language,
      );
      if (!mounted) return;

      if (shouldDeleteOriginals) {
        try {
          final bool deleted = await widget.services.autoLockService
              .runWithAutoLockSuppressed(
                () => widget.services.vaultStorageService.deleteOriginalAssets(
                  result!.sourceAssetIds,
                ),
              );
          if (!mounted) return;
          if (deleted) {
            _showSnackBar(_s.originalsDeletedSuccess);
          } else {
            _showSnackBar(_s.originalsDeleteCancelled);
          }
        } catch (e) {
          if (!mounted) return;
          _showSnackBar(_s.deleteOriginalsError(e));
        }
        await _loadAllItems();
      }
    }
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
      case VaultItemAction.deletePermanently:
        await _deleteSingleItem(item);
      case VaultItemAction.selectMultiple:
        setState(() {
          _selectedIds.add(item.id);
        });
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
    final List<VaultItem> currentItems = _itemsFor(_currentCategory);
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
    return _itemsFor(
      _currentCategory,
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

    return Scaffold(
      backgroundColor: const Color(0xFF0E1624),
      appBar: _isSelectionMode
          ? AppBar(
              backgroundColor: const Color(0xFF102A4C),
              foregroundColor: Colors.white,
              leading: IconButton(
                icon: const Icon(Icons.close),
                tooltip: s.clearSelectionTooltip,
                onPressed: () => setState(() => _selectedIds.clear()),
              ),
              title: Text(s.selectedCountTitle(_selectedIds.length)),
              actions: [
                IconButton(
                  icon: const Icon(Icons.select_all),
                  tooltip: s.selectAllTooltip,
                  onPressed: _isProcessingBatch ? null : _toggleSelectAll,
                ),
                IconButton(
                  icon: const Icon(Icons.restore_rounded),
                  tooltip: s.restoreToGalleryAction,
                  onPressed: _isProcessingBatch ? null : _exportSelectedBatch,
                ),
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
              automaticallyImplyLeading: false,
              backgroundColor: AppTheme.primaryBlue,
              foregroundColor: Colors.white,
              elevation: 0,
              title: Row(
                children: [
                  const Icon(Icons.shield_outlined, size: 22),
                  const SizedBox(width: 10),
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
                    key: const Key('hidden_apps_tab'),
                    icon: const Icon(Icons.apps_rounded, size: 20),
                    text: s.tabHiddenApps,
                  ),
                ],
              ),
            ),
      body: Stack(
        children: [
          TabBarView(
            controller: _tabController,
            children: [
              _buildMediaTabContent(VaultCategory.pribadi, _pribadiItems),
              _buildMediaTabContent(VaultCategory.other, _otherItems),
              HiddenAppsTab(services: widget.services),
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
              tooltip: _isHiddenAppsTab
                  ? s.addHiddenAppTooltip
                  : s.importMediaTooltip,
              onPressed: _onFabPressed,
              child: const Icon(Icons.add),
            ),
    );
  }

  Widget _buildMediaTabContent(VaultCategory category, List<VaultItem> items) {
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
    return _buildCategoryGrid(category, items);
  }

  Widget _buildCategoryGrid(VaultCategory category, List<VaultItem> items) {
    final s = _s;
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadAllItems,
        color: AppTheme.primaryBlue,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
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
                          color: AppTheme.primaryBlue.withValues(alpha: 0.16),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          category == VaultCategory.pribadi
                              ? Icons.lock_person_outlined
                              : Icons.folder_special_outlined,
                          color: const Color(0xFF64B5F6),
                          size: 40,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        s.vaultEmptyPrompt(category),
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
      );
    }

    return RefreshIndicator(
      onRefresh: _loadAllItems,
      color: AppTheme.primaryBlue,
      child: GridView.builder(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 88),
        physics: const AlwaysScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 6,
          mainAxisSpacing: 6,
          childAspectRatio: 1,
        ),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final VaultItem item = items[index];
          final bool selected = _selectedIds.contains(item.id);
          return VaultMediaTile(
            key: ValueKey<String>('${category.folderName}_${item.id}'),
            item: item,
            thumbnailCache: _thumbCache,
            loadThumbnail: widget.services.vaultStorageService.readThumbnailBytes,
            isSelectionMode: _isSelectionMode,
            isSelected: selected,
            onTap: () => _openItem(item, items),
            onLongPress: () => _showItemActions(item),
            onMorePressed: () => _showItemActions(item),
          );
        },
      ),
    );
  }
}
