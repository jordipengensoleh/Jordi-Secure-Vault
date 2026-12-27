import 'dart:collection';
import 'dart:typed_data';

import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/services/locale_service.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:kurs_converter/widgets/vault_media_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

typedef GalleryAlbumsLoader = Future<List<AssetPathEntity>> Function(
  RequestType type,
);

/// Result returned by [MediaPickerScreen], containing the chosen gallery assets
/// and an optional suggested Vault Album name when backing up a gallery album.
class MediaPickerResult {
  const MediaPickerResult({
    required this.assets,
    this.suggestedAlbumName,
  });

  final List<AssetEntity> assets;
  final String? suggestedAlbumName;
}

enum _PickerMediaFilter {
  all(RequestType.common),
  images(RequestType.image),
  videos(RequestType.video);

  const _PickerMediaFilter(this.requestType);
  final RequestType requestType;

  String label(AppStrings s) {
    switch (this) {
      case _PickerMediaFilter.all:
        return s.filterAll;
      case _PickerMediaFilter.images:
        return s.filterPhotos;
      case _PickerMediaFilter.videos:
        return s.filterVideos;
    }
  }
}

enum _PickerViewMode {
  media,
  albums,
}

/// In-app multi-select gallery picker built on `photo_manager` with:
/// - **Select All** / **Deselect All** across the full selected album
/// - **Gallery Albums** view for 1-tap full album backup (with optional automatic
///   creation of a matching Vault Album)
/// - Keeps the user inside the Flutter Activity so vault auto-lock does not fire.
class MediaPickerScreen extends StatefulWidget {
  const MediaPickerScreen({
    super.key,
    required this.targetCategory,
    this.language,
    this.targetVaultAlbumName,
    this.initialShowAlbumsView = false,
    this.albumsLoader,
  });

  final VaultCategory targetCategory;
  final AppLanguage? language;
  final String? targetVaultAlbumName;
  final bool initialShowAlbumsView;
  final GalleryAlbumsLoader? albumsLoader;

  @override
  State<MediaPickerScreen> createState() => _MediaPickerScreenState();
}

class _MediaPickerScreenState extends State<MediaPickerScreen> {
  static const int _pageSize = 60;

  final ScrollController _scrollController = ScrollController();
  final LinkedHashMap<String, AssetEntity> _selectedAssets =
      LinkedHashMap<String, AssetEntity>();
  final VaultThumbnailMemoryCache _thumbCache = VaultThumbnailMemoryCache(
    maxEntries: 240,
  );
  final Map<String, Uint8List?> _albumCovers = <String, Uint8List?>{};

  late _PickerViewMode _viewMode;
  _PickerMediaFilter _filter = _PickerMediaFilter.all;
  List<AssetPathEntity> _albums = <AssetPathEntity>[];
  Map<String, int> _albumCounts = <String, int>{};
  AssetPathEntity? _selectedAlbum;

  List<AssetEntity> _assets = <AssetEntity>[];
  int _currentPage = 0;
  bool _hasMore = true;
  bool _isLoadingAlbums = true;
  bool _isLoadingAssets = false;
  bool _isLoadingMore = false;
  bool _isSelectingAll = false;
  bool _isPreparingAlbumBackup = false;
  bool _saveAsMatchingVaultAlbum = false;
  String? _errorMessage;

  AppStrings _strings(BuildContext context) =>
      widget.language != null ? AppStrings(widget.language!) : context.s;

  bool get _canAutoCreateVaultAlbum =>
      widget.targetVaultAlbumName == null &&
      _selectedAlbum != null &&
      !_selectedAlbum!.isAll;

  int get _selectedAlbumTotalCount =>
      _selectedAlbum == null ? 0 : (_albumCounts[_selectedAlbum!.id] ?? _assets.length);

  @override
  void initState() {
    super.initState();
    _viewMode = widget.initialShowAlbumsView
        ? _PickerViewMode.albums
        : _PickerViewMode.media;
    _scrollController.addListener(_onScroll);
    _loadAlbums();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _thumbCache.clear();
    _albumCovers.clear();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _viewMode != _PickerViewMode.media) {
      return;
    }
    final double threshold = _scrollController.position.maxScrollExtent - 400;
    if (_scrollController.position.pixels >= threshold) {
      _loadNextPage();
    }
  }

  Future<void> _loadAlbums() async {
    setState(() {
      _isLoadingAlbums = true;
      _errorMessage = null;
    });

    try {
      final List<AssetPathEntity> albums = widget.albumsLoader != null
          ? await widget.albumsLoader!(_filter.requestType)
          : await PhotoManager.getAssetPathList(
              type: _filter.requestType,
              hasAll: true,
            );

      final Map<String, int> counts = <String, int>{};
      for (final AssetPathEntity album in albums) {
        counts[album.id] = await album.assetCountAsync;
      }

      if (!mounted) return;

      AssetPathEntity? chosen;
      if (_selectedAlbum != null) {
        for (final a in albums) {
          if (a.id == _selectedAlbum!.id) {
            chosen = a;
            break;
          }
        }
      }
      if (chosen == null && albums.isNotEmpty) {
        chosen = albums.firstWhere(
          (a) => a.isAll,
          orElse: () => albums.first,
        );
      }

      setState(() {
        _albums = albums;
        _albumCounts = counts;
        _selectedAlbum = chosen;
        _isLoadingAlbums = false;
        if (chosen == null || chosen.isAll) {
          _saveAsMatchingVaultAlbum = false;
        }
      });

      _loadAlbumCovers(albums);

      if (chosen != null) {
        await _loadFirstPage(chosen);
      } else {
        setState(() {
          _assets = <AssetEntity>[];
          _hasMore = false;
          _isLoadingAssets = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      final s = _strings(context);
      setState(() {
        _isLoadingAlbums = false;
        _isLoadingAssets = false;
        _errorMessage = s.loadAlbumsError(e);
      });
    }
  }

  Future<void> _loadAlbumCovers(List<AssetPathEntity> albums) async {
    for (final album in albums) {
      if (!mounted) return;
      if (_albumCovers.containsKey(album.id)) continue;
      final count = _albumCounts[album.id] ?? 0;
      if (count <= 0) {
        _albumCovers[album.id] = null;
        continue;
      }
      try {
        final firstList = await album.getAssetListRange(start: 0, end: 1);
        if (!mounted) return;
        if (firstList.isNotEmpty) {
          final bytes = await firstList.first.thumbnailDataWithSize(
            const ThumbnailSize.square(200),
            quality: 70,
          );
          if (!mounted) return;
          setState(() {
            _albumCovers[album.id] = bytes;
          });
        } else {
          _albumCovers[album.id] = null;
        }
      } catch (_) {
        _albumCovers[album.id] = null;
      }
    }
  }

  Future<void> _loadFirstPage(AssetPathEntity album) async {
    setState(() {
      _isLoadingAssets = true;
      _errorMessage = null;
      _assets = <AssetEntity>[];
      _currentPage = 0;
      _hasMore = true;
    });

    try {
      final List<AssetEntity> firstPage = await album.getAssetListPaged(
        page: 0,
        size: _pageSize,
      );
      if (!mounted || _selectedAlbum?.id != album.id) return;

      setState(() {
        _assets = firstPage;
        _currentPage = 1;
        _hasMore = firstPage.length >= _pageSize;
        _isLoadingAssets = false;
      });
    } catch (e) {
      if (!mounted) return;
      final s = _strings(context);
      setState(() {
        _isLoadingAssets = false;
        _errorMessage = s.loadMediaError(e);
      });
    }
  }

  Future<void> _loadNextPage() async {
    final AssetPathEntity? album = _selectedAlbum;
    if (album == null || !_hasMore || _isLoadingMore || _isLoadingAssets) {
      return;
    }

    setState(() {
      _isLoadingMore = true;
    });

    try {
      final List<AssetEntity> nextPage = await album.getAssetListPaged(
        page: _currentPage,
        size: _pageSize,
      );
      if (!mounted || _selectedAlbum?.id != album.id) return;

      setState(() {
        _assets = <AssetEntity>[..._assets, ...nextPage];
        _currentPage += 1;
        _hasMore = nextPage.length >= _pageSize;
        _isLoadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingMore = false;
      });
    }
  }

  Future<List<AssetEntity>> _fetchAllAssetsInAlbum(AssetPathEntity album) async {
    final total = _albumCounts[album.id] ?? await album.assetCountAsync;
    if (total <= 0) {
      return const <AssetEntity>[];
    }
    return album.getAssetListRange(start: 0, end: total);
  }

  Future<void> _selectAllInCurrentAlbum() async {
    final album = _selectedAlbum;
    if (album == null || _isSelectingAll || _isLoadingAssets) return;

    setState(() => _isSelectingAll = true);
    try {
      final allAssets = await _fetchAllAssetsInAlbum(album);
      if (!mounted) return;
      setState(() {
        for (final asset in allAssets) {
          _selectedAssets[asset.id] = asset;
        }
        if (_canAutoCreateVaultAlbum && allAssets.isNotEmpty) {
          _saveAsMatchingVaultAlbum = true;
        }
        _isSelectingAll = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSelectingAll = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_strings(context).loadMediaError(e))),
      );
    }
  }

  void _deselectAll() {
    if (_selectedAssets.isEmpty) return;
    setState(() {
      _selectedAssets.clear();
      _saveAsMatchingVaultAlbum = false;
    });
  }

  Future<void> _backupGalleryAlbum(AssetPathEntity album) async {
    if (_isPreparingAlbumBackup) return;
    final s = _strings(context);
    final albumName = album.isAll ? s.recentAlbumLabel : album.name;
    final count = _albumCounts[album.id] ?? 0;
    if (count <= 0) return;

    var autoCreateVaultAlbum =
        widget.targetVaultAlbumName == null && !album.isAll;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          key: const Key('backup_album_confirm_dialog'),
          title: Text(s.backupAlbumConfirmTitle(albumName)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.backupAlbumConfirmBody(albumName, count)),
              if (widget.targetVaultAlbumName == null && !album.isAll) ...[
                const SizedBox(height: 12),
                CheckboxListTile(
                  key: const Key('auto_create_album_checkbox'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  activeColor: AppTheme.primaryBlue,
                  value: autoCreateVaultAlbum,
                  onChanged: (value) {
                    setDialogState(() {
                      autoCreateVaultAlbum = value ?? true;
                    });
                  },
                  title: Text(
                    s.backupAlbumAutoCreateVaultAlbum,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(s.cancel),
            ),
            FilledButton.icon(
              key: const Key('confirm_backup_album_button'),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primaryBlue,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              icon: const Icon(Icons.backup_rounded, size: 18),
              label: Text(s.backupNowButton),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _isPreparingAlbumBackup = true);
    try {
      final allAssets = await _fetchAllAssetsInAlbum(album);
      if (!mounted) return;
      if (allAssets.isEmpty) {
        setState(() => _isPreparingAlbumBackup = false);
        return;
      }

      Navigator.of(context).pop<MediaPickerResult>(
        MediaPickerResult(
          assets: allAssets,
          suggestedAlbumName: autoCreateVaultAlbum ? albumName : null,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isPreparingAlbumBackup = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.loadMediaError(e))),
      );
    }
  }

  void _openAlbumInMediaView(AssetPathEntity album) {
    setState(() {
      _viewMode = _PickerViewMode.media;
      _selectedAlbum = album;
      _saveAsMatchingVaultAlbum = false;
    });
    _loadFirstPage(album);
  }

  void _onFilterChanged(_PickerMediaFilter filter) {
    if (_filter == filter) return;
    setState(() {
      _filter = filter;
    });
    _loadAlbums();
  }

  void _onAlbumSelected(AssetPathEntity? album) {
    if (album == null || album.id == _selectedAlbum?.id) return;
    setState(() {
      _selectedAlbum = album;
      if (album.isAll) {
        _saveAsMatchingVaultAlbum = false;
      }
    });
    _loadFirstPage(album);
  }

  void _toggleAsset(AssetEntity asset) {
    setState(() {
      if (_selectedAssets.containsKey(asset.id)) {
        _selectedAssets.remove(asset.id);
      } else {
        _selectedAssets[asset.id] = asset;
      }
    });
  }

  int? _selectionOrderOf(String assetId) {
    if (!_selectedAssets.containsKey(assetId)) return null;
    int index = 1;
    for (final String key in _selectedAssets.keys) {
      if (key == assetId) return index;
      index += 1;
    }
    return null;
  }

  void _confirmSelection() {
    if (_selectedAssets.isEmpty) return;
    final String? suggestedAlbum =
        (_canAutoCreateVaultAlbum && _saveAsMatchingVaultAlbum)
            ? _selectedAlbum!.name
            : null;
    Navigator.of(context).pop<MediaPickerResult>(
      MediaPickerResult(
        assets: List<AssetEntity>.from(_selectedAssets.values),
        suggestedAlbumName: suggestedAlbum,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _strings(context);
    final int selectedCount = _selectedAssets.length;

    return Scaffold(
      backgroundColor: const Color(0xFFF4F7FB),
      appBar: AppBar(
        backgroundColor: AppTheme.primaryBlue,
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: s.close,
          onPressed: () => Navigator.of(context).pop<MediaPickerResult>(),
        ),
        titleSpacing: 0,
        title: _viewMode == _PickerViewMode.albums
            ? Text(
                s.pickerModeAlbums,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 18,
                ),
              )
            : _buildAlbumDropdown(s),
        actions: [
          if (_viewMode == _PickerViewMode.media)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: selectedCount > 0
                        ? Colors.white
                        : Colors.white.withValues(alpha: 0.2),
                    foregroundColor: selectedCount > 0
                        ? AppTheme.primaryBlue
                        : Colors.white70,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 6,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  onPressed: selectedCount > 0 ? _confirmSelection : null,
                  child: Text(
                    s.importSelectedButton(selectedCount),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              _buildModeSwitcher(s),
              _buildFilterBar(s),
              if (_viewMode == _PickerViewMode.media &&
                  !_isLoadingAlbums &&
                  _selectedAlbum != null)
                _buildSelectionToolbar(s, selectedCount),
              Expanded(
                child: _viewMode == _PickerViewMode.albums
                    ? _buildAlbumsBody(s)
                    : _buildMediaBody(s),
              ),
              if (_viewMode == _PickerViewMode.media)
                _buildBottomBar(s, selectedCount),
            ],
          ),
          if (_isPreparingAlbumBackup)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black54,
                child: Center(
                  child: Card(
                    margin: const EdgeInsets.all(24),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 20,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(
                            color: AppTheme.primaryBlue,
                          ),
                          const SizedBox(height: 14),
                          Text(
                            s.preparingAlbumBackup,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildModeSwitcher(AppStrings s) {
    return Container(
      color: AppTheme.primaryBlue,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: _ModeTabButton(
              buttonKey: const Key('picker_tab_media'),
              icon: Icons.grid_view_rounded,
              label: s.pickerModeMedia,
              selected: _viewMode == _PickerViewMode.media,
              onTap: () => setState(() => _viewMode = _PickerViewMode.media),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _ModeTabButton(
              buttonKey: const Key('picker_tab_albums'),
              icon: Icons.photo_album_outlined,
              label: s.pickerModeAlbums,
              selected: _viewMode == _PickerViewMode.albums,
              onTap: () => setState(() => _viewMode = _PickerViewMode.albums),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlbumDropdown(AppStrings s) {
    if (_isLoadingAlbums || _albums.isEmpty) {
      return Text(
        s.mediaPickerTitle(widget.targetCategory, 0),
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
      );
    }

    return DropdownButtonHideUnderline(
      child: DropdownButton<AssetPathEntity>(
        value: _selectedAlbum,
        dropdownColor: const Color(0xFF0F294A),
        iconEnabledColor: Colors.white,
        isExpanded: true,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        items: _albums.map((AssetPathEntity album) {
          final String displayName =
              album.isAll ? s.recentAlbumLabel : album.name;
          final int count = _albumCounts[album.id] ?? 0;
          return DropdownMenuItem<AssetPathEntity>(
            value: album,
            child: Text(
              '$displayName ($count)',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          );
        }).toList(),
        onChanged: _onAlbumSelected,
      ),
    );
  }

  Widget _buildFilterBar(AppStrings s) {
    final String targetBadge = widget.targetVaultAlbumName != null
        ? '${s.targetAlbumLockedPrefix} ${widget.targetVaultAlbumName!}'
        : s.categoryLabel(widget.targetCategory);

    return Container(
      width: double.infinity,
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: _PickerMediaFilter.values.map((filter) {
                  final bool selected = _filter == filter;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(filter.label(s)),
                      selected: selected,
                      selectedColor: AppTheme.primaryBlue.withValues(
                        alpha: 0.16,
                      ),
                      labelStyle: TextStyle(
                        color: selected
                            ? AppTheme.primaryBlue
                            : Colors.grey.shade800,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                      side: BorderSide(
                        color: selected
                            ? AppTheme.primaryBlue
                            : Colors.grey.shade300,
                      ),
                      onSelected: (_) => _onFilterChanged(filter),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.primaryBlue.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                targetBadge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppTheme.primaryBlue,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectionToolbar(AppStrings s, int selectedCount) {
    final int albumTotal = _selectedAlbumTotalCount;
    return Container(
      key: const Key('picker_selection_toolbar'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF4FB),
        border: Border(
          top: BorderSide(color: Colors.grey.shade200),
          bottom: BorderSide(color: Colors.grey.shade300),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('picker_select_all_button'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.primaryBlue,
                side: const BorderSide(color: AppTheme.primaryBlue),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              ),
              onPressed: (_isSelectingAll || albumTotal == 0)
                  ? null
                  : _selectAllInCurrentAlbum,
              icon: _isSelectingAll
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: AppTheme.primaryBlue,
                      ),
                    )
                  : const Icon(Icons.select_all_rounded, size: 18),
              label: Text(
                albumTotal > 0
                    ? '${s.selectAllButton} ($albumTotal)'
                    : s.selectAllButton,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('picker_deselect_all_button'),
              style: OutlinedButton.styleFrom(
                foregroundColor: selectedCount > 0
                    ? Colors.redAccent
                    : Colors.grey.shade500,
                side: BorderSide(
                  color: selectedCount > 0
                      ? Colors.redAccent.withValues(alpha: 0.7)
                      : Colors.grey.shade300,
                ),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              ),
              onPressed: selectedCount > 0 ? _deselectAll : null,
              icon: const Icon(Icons.deselect_rounded, size: 18),
              label: Text(
                s.deselectAllButton,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlbumsBody(AppStrings s) {
    if (_isLoadingAlbums) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.primaryBlue),
      );
    }

    if (_errorMessage != null) {
      return _buildErrorBody(s);
    }

    final nonEmptyAlbums = _albums
        .where((album) => (_albumCounts[album.id] ?? 0) > 0)
        .toList(growable: false);

    if (nonEmptyAlbums.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.photo_album_outlined,
                size: 56,
                color: Colors.grey.shade400,
              ),
              const SizedBox(height: 12),
              Text(
                s.noGalleryAlbumsFound,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.grey.shade700,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      itemCount: nonEmptyAlbums.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final album = nonEmptyAlbums[index];
        final albumName = album.isAll ? s.recentAlbumLabel : album.name;
        final count = _albumCounts[album.id] ?? 0;
        final coverBytes = _albumCovers[album.id];

        return Card(
          key: Key('gallery_album_card_${album.id}'),
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.grey.shade200),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _openAlbumInMediaView(album),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: coverBytes != null && coverBytes.isNotEmpty
                        ? Image.memory(
                            coverBytes,
                            width: 60,
                            height: 60,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                          )
                        : Container(
                            width: 60,
                            height: 60,
                            color: AppTheme.surfaceSoftBlue,
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.photo_album_rounded,
                              color: AppTheme.primaryBlue,
                              size: 28,
                            ),
                          ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          albumName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          s.albumItemCount(count),
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: Key('backup_gallery_album_${album.id}'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.primaryBlue,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    onPressed: () => _backupGalleryAlbum(album),
                    icon: const Icon(Icons.backup_rounded, size: 16),
                    label: Text(
                      s.backupAlbumShortButton,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMediaBody(AppStrings s) {
    if (_isLoadingAlbums || _isLoadingAssets) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.primaryBlue),
      );
    }

    if (_errorMessage != null) {
      return _buildErrorBody(s);
    }

    if (_assets.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.photo_library_outlined,
                size: 56,
                color: Colors.grey.shade400,
              ),
              const SizedBox(height: 12),
              Text(
                s.noMediaInAlbum,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.grey.shade700,
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return GridView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.all(6),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 4,
        mainAxisSpacing: 4,
      ),
      itemCount: _assets.length + (_isLoadingMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _assets.length) {
          return const Center(
            child: SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: AppTheme.primaryBlue,
              ),
            ),
          );
        }

        final AssetEntity asset = _assets[index];
        final int? order = _selectionOrderOf(asset.id);
        return _PickerAssetTile(
          key: ValueKey<String>(asset.id),
          asset: asset,
          cache: _thumbCache,
          selectionOrder: order,
          onTap: () => _toggleAsset(asset),
        );
      },
    );
  }

  Widget _buildErrorBody(AppStrings s) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline,
              size: 48,
              color: Colors.redAccent,
            ),
            const SizedBox(height: 12),
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey.shade700),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primaryBlue,
              ),
              onPressed: _loadAlbums,
              icon: const Icon(Icons.refresh),
              label: Text(s.retry),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar(AppStrings s, int selectedCount) {
    final bool showAlbumToggle =
        _canAutoCreateVaultAlbum && selectedCount > 0;
    final String destinationLine = widget.targetVaultAlbumName != null
        ? '${s.targetAlbumLockedPrefix} ${widget.targetVaultAlbumName!}'
        : (_canAutoCreateVaultAlbum && _saveAsMatchingVaultAlbum)
        ? s.saveAsVaultAlbumOption(_selectedAlbum!.name)
        : s.willEncryptToTab(widget.targetCategory);

    return Material(
      elevation: 8,
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showAlbumToggle)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: InkWell(
                    key: const Key('save_as_vault_album_checkbox'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => setState(() {
                      _saveAsMatchingVaultAlbum = !_saveAsMatchingVaultAlbum;
                    }),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 28,
                          height: 28,
                          child: Checkbox(
                            value: _saveAsMatchingVaultAlbum,
                            activeColor: AppTheme.primaryBlue,
                            onChanged: (v) => setState(() {
                              _saveAsMatchingVaultAlbum = v ?? false;
                            }),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            s.saveAsVaultAlbumOption(_selectedAlbum!.name),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.primaryBlue,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          s.selectedFilesTitle(selectedCount),
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          destinationLine,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.grey.shade600,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const Key('picker_import_button'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.primaryBlue,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 12,
                      ),
                    ),
                    onPressed: selectedCount > 0 ? _confirmSelection : null,
                    icon: const Icon(Icons.lock_outline, size: 18),
                    label: Text(s.importSelectedButton(selectedCount)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  const _ModeTabButton({
    required this.buttonKey,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Key buttonKey;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? Colors.white
          : Colors.white.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: buttonKey,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? AppTheme.primaryBlue : Colors.white,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: selected ? AppTheme.primaryBlue : Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickerAssetTile extends StatefulWidget {
  const _PickerAssetTile({
    super.key,
    required this.asset,
    required this.cache,
    required this.selectionOrder,
    required this.onTap,
  });

  final AssetEntity asset;
  final VaultThumbnailMemoryCache cache;
  final int? selectionOrder;
  final VoidCallback onTap;

  @override
  State<_PickerAssetTile> createState() => _PickerAssetTileState();
}

class _PickerAssetTileState extends State<_PickerAssetTile> {
  Uint8List? _thumbBytes;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadThumb();
  }

  @override
  void didUpdateWidget(covariant _PickerAssetTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.asset.id != widget.asset.id) {
      _loadThumb();
    }
  }

  Future<void> _loadThumb() async {
    final Uint8List? cached = widget.cache.get(widget.asset.id);
    if (cached != null) {
      if (!mounted) return;
      setState(() {
        _thumbBytes = cached;
        _loading = false;
      });
      return;
    }

    try {
      final Uint8List? data = await widget.asset.thumbnailDataWithSize(
        const ThumbnailSize.square(240),
        quality: 75,
      );
      if (!mounted) return;
      if (data != null && data.isNotEmpty) {
        widget.cache.put(widget.asset.id, data);
      }
      setState(() {
        _thumbBytes = data;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _thumbBytes = null;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isSelected = widget.selectionOrder != null;
    final bool isVideo = widget.asset.type == AssetType.video;

    return GestureDetector(
      onTap: widget.onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_thumbBytes != null)
              Image.memory(
                _thumbBytes!,
                fit: BoxFit.cover,
                gaplessPlayback: true,
              )
            else
              Container(
                color: const Color(0xFFDCE3EE),
                alignment: Alignment.center,
                child: _loading
                    ? const SizedBox.shrink()
                    : Icon(
                        isVideo
                            ? Icons.videocam_outlined
                            : Icons.image_outlined,
                        color: Colors.grey.shade500,
                      ),
              ),
            if (isVideo)
              Positioned(
                right: 5,
                bottom: 5,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 12,
                      ),
                      const SizedBox(width: 2),
                      Text(
                        formatVaultDuration(widget.asset.videoDuration),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (isSelected)
              Container(
                decoration: BoxDecoration(
                  color: AppTheme.primaryBlue.withValues(alpha: 0.25),
                  border: Border.all(color: AppTheme.primaryBlue, width: 3),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            Positioned(
              top: 6,
              right: 6,
              child: Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppTheme.primaryBlue
                      : Colors.black.withValues(alpha: 0.4),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.8),
                ),
                child: isSelected
                    ? Text(
                        '${widget.selectionOrder}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
