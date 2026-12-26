import 'dart:collection';
import 'dart:typed_data';

import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:kurs_converter/widgets/vault_item_actions_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';

/// Fullscreen dark photo viewer with pinch-to-zoom, double-tap zoom,
/// horizontal swipe across all images in the active tab, and item actions.
class PhotoViewerScreen extends StatefulWidget {
  const PhotoViewerScreen({
    super.key,
    required this.services,
    required this.items,
    this.initialIndex = 0,
  });

  final AppServices services;
  final List<VaultItem> items;
  final int initialIndex;

  @override
  State<PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<PhotoViewerScreen> {
  static const int _maxCachedImages = 6;

  late List<VaultItem> _items;
  late int _currentIndex;
  late PageController _pageController;

  final LinkedHashMap<String, Uint8List> _imageCache =
      LinkedHashMap<String, Uint8List>();
  final Set<String> _loadingIds = <String>{};
  final Map<String, Object> _errors = <String, Object>{};

  bool _showChrome = true;
  bool _isBusy = false;
  bool _hasChanges = false;

  AppStrings get _s => AppStrings(widget.services.localeService.language);

  @override
  void initState() {
    super.initState();
    _items = List<VaultItem>.from(widget.items);
    final int safeIndex = _items.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, _items.length - 1);
    _currentIndex = safeIndex;
    _pageController = PageController(initialPage: safeIndex);

    if (_items.isNotEmpty) {
      _preloadAround(_currentIndex);
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _imageCache.clear();
    _loadingIds.clear();
    _errors.clear();
    super.dispose();
  }

  VaultItem get _currentItem => _items[_currentIndex];

  void _preloadAround(int index) {
    _ensureLoaded(index);
    if (index + 1 < _items.length) {
      _ensureLoaded(index + 1);
    }
    if (index - 1 >= 0) {
      _ensureLoaded(index - 1);
    }
  }

  Future<void> _ensureLoaded(int index) async {
    if (index < 0 || index >= _items.length) return;
    final VaultItem item = _items[index];
    if (_imageCache.containsKey(item.id) || _loadingIds.contains(item.id)) {
      return;
    }

    _loadingIds.add(item.id);
    _errors.remove(item.id);

    try {
      final Uint8List bytes = await widget.services.vaultStorageService
          .readImageBytes(item);
      if (!mounted) return;
      _putInCache(item.id, bytes);
      setState(() {
        _loadingIds.remove(item.id);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingIds.remove(item.id);
        _errors[item.id] = e;
      });
    }
  }

  void _putInCache(String id, Uint8List bytes) {
    _imageCache.remove(id);
    while (_imageCache.length >= _maxCachedImages) {
      _imageCache.remove(_imageCache.keys.first);
    }
    _imageCache[id] = bytes;
  }

  void _toggleChrome() {
    setState(() {
      _showChrome = !_showChrome;
    });
  }

  void _closeViewer() {
    Navigator.of(context).pop<bool>(_hasChanges);
  }

  Future<void> _exportCurrent() async {
    if (_isBusy || _items.isEmpty) return;
    final VaultItem item = _currentItem;
    setState(() => _isBusy = true);
    try {
      await widget.services.vaultStorageService.exportItemToGallery(item);
      if (!mounted) return;
      final String folder = exportDestinationFolder(item);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 96),
            content: Text(_s.exportedToFolder(folder)),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 96),
            content: Text(_s.exportFailed(e)),
          ),
        );
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _moveCurrent() async {
    if (_isBusy || _items.isEmpty) return;
    final VaultItem item = _currentItem;
    final VaultCategory target = oppositeVaultCategory(item.category);
    setState(() => _isBusy = true);

    try {
      await widget.services.vaultStorageService.moveItem(item, target);
      if (!mounted) return;
      _hasChanges = true;
      _removeCurrentFromViewer(feedback: _s.movedToCategory(target));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_s.moveFailed(e))),
      );
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _deleteCurrent() async {
    if (_isBusy || _items.isEmpty) return;
    final VaultItem item = _currentItem;
    final bool confirmed = await showDeleteConfirmationDialog(
      context,
      count: 1,
      itemName: item.originalName,
      language: widget.services.localeService.language,
    );
    if (!confirmed || !mounted) return;

    setState(() => _isBusy = true);
    try {
      await widget.services.vaultStorageService.deleteItemPermanently(item);
      if (!mounted) return;
      _hasChanges = true;
      _removeCurrentFromViewer(feedback: _s.itemDeletedPermanently);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_s.deleteFailed(e))),
      );
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  void _removeCurrentFromViewer({required String feedback}) {
    final VaultItem removed = _items.removeAt(_currentIndex);
    _imageCache.remove(removed.id);
    _errors.remove(removed.id);

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 96),
          content: Text(feedback),
        ),
      );

    if (_items.isEmpty) {
      Navigator.of(context).pop<bool>(true);
      return;
    }

    final int nextIndex = _currentIndex.clamp(0, _items.length - 1);
    setState(() {
      _currentIndex = nextIndex;
    });
    if (_pageController.hasClients) {
      _pageController.jumpToPage(nextIndex);
    }
    _preloadAround(nextIndex);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    if (_items.isEmpty) {
      return Theme(
        data: AppTheme.vaultDarkViewerTheme,
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
          ),
          body: Center(
            child: Text(
              s.noPhotosToDisplay,
              style: const TextStyle(color: Colors.white70),
            ),
          ),
        ),
      );
    }

    final VaultItem activeItem = _currentItem;
    final VaultCategory targetCategory = oppositeVaultCategory(
      activeItem.category,
    );

    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, bool? result) {
        if (!didPop) {
          _closeViewer();
        }
      },
      child: Theme(
        data: AppTheme.vaultDarkViewerTheme,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              PhotoViewGallery.builder(
                itemCount: _items.length,
                pageController: _pageController,
                backgroundDecoration: const BoxDecoration(color: Colors.black),
                scrollPhysics: const BouncingScrollPhysics(),
                onPageChanged: (int index) {
                  setState(() {
                    _currentIndex = index;
                  });
                  _preloadAround(index);
                },
                builder: (BuildContext context, int index) {
                  final VaultItem item = _items[index];
                  final Uint8List? bytes = _imageCache[item.id];
                  final Object? error = _errors[item.id];

                  if (bytes != null) {
                    return PhotoViewGalleryPageOptions(
                      imageProvider: MemoryImage(bytes),
                      initialScale: PhotoViewComputedScale.contained,
                      minScale: PhotoViewComputedScale.contained,
                      maxScale: PhotoViewComputedScale.covered * 4.0,
                      heroAttributes: PhotoViewHeroAttributes(
                        tag: 'vault_item_${item.id}',
                      ),
                      onTapUp: (context, details, controllerValue) =>
                          _toggleChrome(),
                      errorBuilder: (context, err, stack) => Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.broken_image_outlined,
                              color: Colors.white54,
                              size: 48,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              s.failedToDisplayImage,
                              style: const TextStyle(color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  if (error != null) {
                    return PhotoViewGalleryPageOptions.customChild(
                      disableGestures: true,
                      child: GestureDetector(
                        onTap: _toggleChrome,
                        child: Center(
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
                                  s.photoDecryptError(error),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.white70),
                                ),
                                const SizedBox(height: 16),
                                OutlinedButton.icon(
                                  onPressed: () => _ensureLoaded(index),
                                  icon: const Icon(Icons.refresh),
                                  label: Text(s.retry),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }

                  return PhotoViewGalleryPageOptions.customChild(
                    disableGestures: true,
                    child: GestureDetector(
                      onTap: _toggleChrome,
                      child: const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      ),
                    ),
                  );
                },
              ),
              // Top translucent bar
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  ignoring: !_showChrome,
                  child: AnimatedOpacity(
                    opacity: _showChrome ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.78),
                            Colors.black.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                      child: SafeArea(
                        bottom: false,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                icon: const Icon(
                                  Icons.arrow_back,
                                  color: Colors.white,
                                ),
                                tooltip: s.backTooltip,
                                onPressed: _closeViewer,
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      activeItem.originalName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${_currentIndex + 1}/${_items.length}',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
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
              // Bottom translucent action bar
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: IgnorePointer(
                  ignoring: !_showChrome,
                  child: AnimatedOpacity(
                    opacity: _showChrome ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.bottomCenter,
                          end: Alignment.topCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.85),
                            Colors.black.withValues(alpha: 0.0),
                          ],
                        ),
                      ),
                      child: SafeArea(
                        top: false,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              _ViewerActionButton(
                                icon: Icons.restore_rounded,
                                label: s.restoreToGalleryAction,
                                onPressed: _isBusy ? null : _exportCurrent,
                              ),
                              _ViewerActionButton(
                                icon: Icons.drive_file_move_outline,
                                label: s.moveToCategoryAction(targetCategory),
                                onPressed: _isBusy ? null : _moveCurrent,
                              ),
                              _ViewerActionButton(
                                icon: Icons.delete_forever_rounded,
                                label: s.deletePermanentButton,
                                color: Colors.redAccent,
                                onPressed: _isBusy ? null : _deleteCurrent,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_isBusy)
                const Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black45,
                    child: Center(
                      child: CircularProgressIndicator(color: Colors.white),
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

class _ViewerActionButton extends StatelessWidget {
  const _ViewerActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color = Colors.white,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: onPressed == null ? Colors.white38 : color),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: onPressed == null ? Colors.white38 : color,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
