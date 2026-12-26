import 'dart:collection';
import 'dart:typed_data';

import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/services/locale_service.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:kurs_converter/widgets/vault_media_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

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

/// In-app multi-select gallery picker built on `photo_manager`.
///
/// Keeps the user inside the Flutter Activity so the vault auto-lock does not
/// trigger while browsing media to import.
class MediaPickerScreen extends StatefulWidget {
  const MediaPickerScreen({
    super.key,
    required this.targetCategory,
    this.language,
  });

  final VaultCategory targetCategory;
  final AppLanguage? language;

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
  String? _errorMessage;

  AppStrings _strings(BuildContext context) =>
      widget.language != null ? AppStrings(widget.language!) : context.s;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadAlbums();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _thumbCache.clear();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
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
      final List<AssetPathEntity> albums = await PhotoManager.getAssetPathList(
        type: _filter.requestType,
        hasAll: true,
      );

      final Map<String, int> counts = <String, int>{};
      for (final AssetPathEntity album in albums) {
        counts[album.id] = await album.assetCountAsync;
      }

      if (!mounted) return;

      AssetPathEntity? chosen;
      if (albums.isNotEmpty) {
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
      });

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
    Navigator.of(context).pop<List<AssetEntity>>(
      List<AssetEntity>.from(_selectedAssets.values),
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
          onPressed: () => Navigator.of(context).pop<List<AssetEntity>>(),
        ),
        titleSpacing: 0,
        title: _buildAlbumDropdown(s),
        actions: [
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
      body: Column(
        children: [
          _buildFilterBar(s),
          Expanded(child: _buildBody(s)),
          _buildBottomBar(s, selectedCount),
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
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppTheme.primaryBlue.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              s.categoryLabel(widget.targetCategory),
              style: const TextStyle(
                color: AppTheme.primaryBlue,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(AppStrings s) {
    if (_isLoadingAlbums || _isLoadingAssets) {
      return const Center(
        child: CircularProgressIndicator(color: AppTheme.primaryBlue),
      );
    }

    if (_errorMessage != null) {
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

  Widget _buildBottomBar(AppStrings s, int selectedCount) {
    return Material(
      elevation: 8,
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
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
                      s.willEncryptToTab(widget.targetCategory),
                      style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (selectedCount > 0)
                TextButton(
                  onPressed: () {
                    setState(() {
                      _selectedAssets.clear();
                    });
                  },
                  child: Text(s.resetButton),
                ),
              const SizedBox(width: 6),
              FilledButton.icon(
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
