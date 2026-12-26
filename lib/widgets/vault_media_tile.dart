import 'dart:collection';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/theme/app_theme.dart';

/// Formats a media duration into `MM:SS` or `HH:MM:SS` for video overlays.
String formatVaultDuration(Duration duration) {
  final int totalSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  final int hours = totalSeconds ~/ 3600;
  final int minutes = (totalSeconds % 3600) ~/ 60;
  final int seconds = totalSeconds % 60;

  final String mm = minutes.toString().padLeft(2, '0');
  final String ss = seconds.toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:$mm:$ss';
  }
  return '$mm:$ss';
}

/// Bounded in-memory LRU cache for decrypted thumbnails.
///
/// Decrypted thumbnail bytes are kept strictly in RAM and cleared when the
/// vault screen is disposed or locked; nothing is ever written to disk.
class VaultThumbnailMemoryCache {
  VaultThumbnailMemoryCache({this.maxEntries = 180});

  final int maxEntries;
  final LinkedHashMap<String, Uint8List> _entries =
      LinkedHashMap<String, Uint8List>();

  Uint8List? get(String key) {
    final Uint8List? value = _entries.remove(key);
    if (value != null) {
      _entries[key] = value;
    }
    return value;
  }

  void put(String key, Uint8List bytes) {
    if (maxEntries <= 0) return;
    _entries.remove(key);
    while (_entries.length >= maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    _entries[key] = bytes;
  }

  void remove(String key) {
    _entries.remove(key);
  }

  void clear() {
    _entries.clear();
  }

  int get length => _entries.length;
}

/// Grid tile displaying an encrypted [VaultItem] thumbnail decrypted in-memory.
class VaultMediaTile extends StatefulWidget {
  const VaultMediaTile({
    super.key,
    required this.item,
    required this.loadThumbnail,
    this.thumbnailCache,
    this.isSelectionMode = false,
    this.isSelected = false,
    required this.onTap,
    required this.onLongPress,
    this.onMorePressed,
  });

  final VaultItem item;
  final Future<Uint8List?> Function(VaultItem item) loadThumbnail;
  final VaultThumbnailMemoryCache? thumbnailCache;
  final bool isSelectionMode;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback? onMorePressed;

  @override
  State<VaultMediaTile> createState() => _VaultMediaTileState();
}

class _VaultMediaTileState extends State<VaultMediaTile> {
  Uint8List? _bytes;
  bool _loading = true;
  bool _loadFailed = false;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _loadThumbnail();
  }

  @override
  void didUpdateWidget(covariant VaultMediaTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id ||
        oldWidget.item.category != widget.item.category ||
        oldWidget.item.encryptedThumbName != widget.item.encryptedThumbName) {
      _loadThumbnail();
    }
  }

  @override
  void dispose() {
    _bytes = null;
    super.dispose();
  }

  Future<void> _loadThumbnail() async {
    final int generation = ++_loadGeneration;
    final Uint8List? cached = widget.thumbnailCache?.get(widget.item.id);
    if (cached != null) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _bytes = cached;
        _loading = false;
        _loadFailed = false;
      });
      return;
    }

    if (mounted) {
      setState(() {
        _bytes = null;
        _loading = true;
        _loadFailed = false;
      });
    }

    try {
      final Uint8List? data = await widget.loadThumbnail(widget.item);
      if (!mounted || generation != _loadGeneration) return;
      if (data != null && data.isNotEmpty) {
        widget.thumbnailCache?.put(widget.item.id, data);
      }
      setState(() {
        _bytes = (data != null && data.isNotEmpty) ? data : null;
        _loading = false;
        _loadFailed = data == null || data.isEmpty;
      });
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _bytes = null;
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isVideo = widget.item.mediaType == VaultMediaType.video;

    return Material(
      color: const Color(0xFF1A2332),
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _buildThumbnailContent(isVideo),
            if (isVideo) _buildVideoOverlay(),
            if (!widget.isSelectionMode && widget.onMorePressed != null)
              Positioned(
                top: 4,
                right: 4,
                child: Material(
                  color: Colors.black45,
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: widget.onMorePressed,
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(
                        Icons.more_vert,
                        size: 16,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            if (widget.isSelectionMode) _buildSelectionOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _buildThumbnailContent(bool isVideo) {
    if (_loading) {
      return Container(
        color: const Color(0xFF1F2B3D),
        alignment: Alignment.center,
        child: Icon(
          isVideo ? Icons.videocam_outlined : Icons.image_outlined,
          color: Colors.white24,
          size: 28,
        ),
      );
    }

    if (_bytes != null && !_loadFailed) {
      return Image.memory(
        _bytes!,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) => _buildFallback(isVideo),
      );
    }

    return _buildFallback(isVideo);
  }

  Widget _buildFallback(bool isVideo) {
    return Container(
      color: const Color(0xFF1F2B3D),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isVideo ? Icons.movie_outlined : Icons.broken_image_outlined,
            color: Colors.white54,
            size: 28,
          ),
          const SizedBox(height: 4),
          Text(
            widget.item.originalName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white60, fontSize: 10),
          ),
        ],
      ),
    );
  }

  Widget _buildVideoOverlay() {
    final Duration duration = Duration(milliseconds: widget.item.durationMs);
    return Stack(
      fit: StackFit.expand,
      children: [
        const IgnorePointer(
          child: Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black45,
                shape: BoxShape.circle,
              ),
              child: Padding(
                padding: EdgeInsets.all(6),
                child: Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
            ),
          ),
        ),
        Positioned(
          right: 5,
          bottom: 5,
          child: IgnorePointer(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
                    formatVaultDuration(duration),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSelectionOverlay() {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        color: widget.isSelected
            ? AppTheme.primaryBlue.withValues(alpha: 0.28)
            : Colors.black.withValues(alpha: 0.12),
        border: widget.isSelected
            ? Border.all(color: AppTheme.primaryBlue, width: 3)
            : null,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Align(
        alignment: Alignment.topRight,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: widget.isSelected
                  ? AppTheme.primaryBlue
                  : Colors.black.withValues(alpha: 0.45),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 1.8),
            ),
            child: widget.isSelected
                ? const Icon(Icons.check, color: Colors.white, size: 15)
                : null,
          ),
        ),
      ),
    );
  }
}
