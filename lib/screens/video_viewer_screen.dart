import 'package:chewie/chewie.dart';
import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:kurs_converter/widgets/vault_album_dialogs.dart';
import 'package:kurs_converter/widgets/vault_item_actions_sheet.dart';
import 'package:kurs_converter/widgets/vault_media_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

/// Fullscreen dark in-app video player streaming decrypted bytes exclusively
/// from the local `127.0.0.1` loopback HTTP server.
///
/// Never launches an external media player and never writes plaintext video
/// caches to disk.
class VideoViewerScreen extends StatefulWidget {
  const VideoViewerScreen({
    super.key,
    required this.services,
    required this.item,
  });

  final AppServices services;
  final VaultItem item;

  @override
  State<VideoViewerScreen> createState() => _VideoViewerScreenState();
}

class _VideoViewerScreenState extends State<VideoViewerScreen> {
  Uri? _streamUrl;
  VideoPlayerController? _videoPlayerController;
  ChewieController? _chewieController;

  bool _isInitializing = true;
  bool _isBusy = false;
  bool _hasChanges = false;
  Object? _playError;

  AppStrings get _s => AppStrings(widget.services.localeService.language);

  @override
  void initState() {
    super.initState();
    _initializePlayer();
  }

  @override
  void dispose() {
    _disposeControllersSync();
    super.dispose();
  }

  void _disposeControllersSync() {
    final ChewieController? chewie = _chewieController;
    final VideoPlayerController? video = _videoPlayerController;
    final Uri? streamUrl = _streamUrl;

    _chewieController = null;
    _videoPlayerController = null;
    _streamUrl = null;

    chewie?.dispose();
    video?.dispose();
    if (streamUrl != null) {
      widget.services.vaultStorageService.closeVideoStreamUrl(streamUrl);
    }
  }

  Future<void> _stopAndReleasePlayer() async {
    final VideoPlayerController? video = _videoPlayerController;
    if (video != null && video.value.isInitialized) {
      try {
        await video.pause();
      } catch (_) {
        // Best-effort pause before disposing controller.
      }
    }
    _disposeControllersSync();
  }

  Future<void> _initializePlayer() async {
    _disposeControllersSync();
    setState(() {
      _isInitializing = true;
      _playError = null;
    });

    Uri? openedUrl;
    VideoPlayerController? vpController;
    try {
      openedUrl = await widget.services.vaultStorageService.openVideoStreamUrl(
        widget.item,
      );
      if (!mounted) {
        widget.services.vaultStorageService.closeVideoStreamUrl(openedUrl);
        return;
      }

      vpController = VideoPlayerController.networkUrl(openedUrl);
      await vpController.initialize();
      if (!mounted) {
        vpController.dispose();
        widget.services.vaultStorageService.closeVideoStreamUrl(openedUrl);
        return;
      }

      final ChewieController chewie = ChewieController(
        videoPlayerController: vpController,
        autoPlay: true,
        looping: false,
        allowMuting: true,
        allowPlaybackSpeedChanging: true,
        allowFullScreen: true,
        allowCasting: false,
        showControls: true,
        showControlsOnInitialize: true,
        materialProgressColors: ChewieProgressColors(
          playedColor: AppTheme.primaryBlue,
          handleColor: Colors.white,
          backgroundColor: Colors.white24,
          bufferedColor: Colors.white54,
        ),
        errorBuilder: (context, errorMessage) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.error_outline,
                  color: Colors.redAccent,
                  size: 44,
                ),
                const SizedBox(height: 10),
                Text(
                  errorMessage,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
              ],
            ),
          ),
        ),
      );

      _streamUrl = openedUrl;
      _videoPlayerController = vpController;
      _chewieController = chewie;

      setState(() {
        _isInitializing = false;
      });
    } catch (e) {
      vpController?.dispose();
      if (openedUrl != null) {
        widget.services.vaultStorageService.closeVideoStreamUrl(openedUrl);
      }
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _playError = e;
      });
    }
  }

  void _closeViewer() {
    Navigator.of(context).pop<bool>(_hasChanges);
  }

  Future<void> _exportVideo() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      await widget.services.vaultStorageService.exportItemToGallery(
        widget.item,
      );
      if (!mounted) return;
      final String folder = exportDestinationFolder(widget.item);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_s.exportedToFolder(folder))),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_s.exportFailed(e))),
      );
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _moveVideo() async {
    if (_isBusy) return;
    final VaultCategory target = oppositeVaultCategory(widget.item.category);
    setState(() => _isBusy = true);

    try {
      await _stopAndReleasePlayer();
      await widget.services.vaultStorageService.moveItem(widget.item, target);
      if (!mounted) return;
      _hasChanges = true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_s.movedToCategory(target))),
      );
      Navigator.of(context).pop<bool>(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_s.moveFailed(e))),
      );
    }
  }

  Future<void> _deleteVideo() async {
    if (_isBusy) return;
    final bool confirmed = await showDeleteConfirmationDialog(
      context,
      count: 1,
      itemName: widget.item.originalName,
      language: widget.services.localeService.language,
    );
    if (!confirmed || !mounted) return;

    setState(() => _isBusy = true);
    try {
      await _stopAndReleasePlayer();
      await widget.services.vaultStorageService.deleteItemPermanently(
        widget.item,
      );
      if (!mounted) return;
      _hasChanges = true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_s.itemDeletedPermanently)),
      );
      Navigator.of(context).pop<bool>(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_s.deleteFailed(e))),
      );
    }
  }

  Future<void> _openActionsMenu() async {
    final VaultItemAction? action = await showVaultItemActionsSheet(
      context,
      widget.item,
      showSelectMultiple: false,
      language: widget.services.localeService.language,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case VaultItemAction.exportToGallery:
        await _exportVideo();
      case VaultItemAction.moveCategory:
        await _moveVideo();
      case VaultItemAction.moveToAlbum:
        await _moveVideoToAlbum();
      case VaultItemAction.deletePermanently:
        await _deleteVideo();
      case VaultItemAction.selectMultiple:
        break;
    }
  }

  Future<void> _moveVideoToAlbum() async {
    if (_isBusy) return;
    final allAlbums = await widget.services.vaultStorageService.listAllAlbums();
    if (!mounted) return;

    final selection = await showChooseVaultAlbumSheet(
      context,
      albums: allAlbums,
      currentAlbumId: widget.item.albumId,
      language: widget.services.localeService.language,
      onCreateNewAlbum: () async {
        final name = await showAlbumNameDialog(
          context,
          language: widget.services.localeService.language,
        );
        if (name == null) return null;
        return widget.services.vaultStorageService.createAlbum(
          name: name,
          category: widget.item.category,
        );
      },
    );
    if (selection == null || !mounted) return;

    setState(() => _isBusy = true);
    try {
      final categoryChanges =
          selection.album != null &&
          selection.album!.category != widget.item.category;
      if (categoryChanges) {
        await _stopAndReleasePlayer();
      }
      await widget.services.vaultStorageService.moveItemToAlbum(
        widget.item,
        selection.album?.id,
      );
      if (!mounted) return;
      _hasChanges = true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            selection.album == null
                ? _s.removedFromAlbumSuccess
                : _s.movedToAlbumSuccess(selection.album!.name),
          ),
        ),
      );
      if (categoryChanges) {
        Navigator.of(context).pop<bool>(true);
      }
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

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final VaultCategory targetCategory = oppositeVaultCategory(
      widget.item.category,
    );
    final String sizeText = VaultStorageStats.formatBytes(
      widget.item.originalSizeBytes,
    );
    final String subtitle = widget.item.durationMs > 0
        ? '${formatVaultDuration(Duration(milliseconds: widget.item.durationMs))} • $sizeText'
        : sizeText;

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
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              tooltip: s.backTooltip,
              onPressed: _closeViewer,
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.item.originalName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
              ],
            ),
            actions: [
              IconButton(
                icon: const Icon(Icons.more_vert),
                tooltip: s.videoOptionsTooltip,
                onPressed: _isBusy ? null : _openActionsMenu,
              ),
            ],
          ),
          body: Stack(
            children: [
              Positioned.fill(child: _buildPlayerArea(s)),
              if (_isBusy)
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
          bottomNavigationBar: Container(
            color: const Color(0xFF0D1117),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _VideoActionButton(
                      icon: Icons.restore_rounded,
                      label: s.restoreToGalleryAction,
                      onPressed: _isBusy ? null : _exportVideo,
                    ),
                    _VideoActionButton(
                      icon: Icons.drive_file_move_outline,
                      label: s.moveToCategoryAction(targetCategory),
                      onPressed: _isBusy ? null : _moveVideo,
                    ),
                    _VideoActionButton(
                      icon: Icons.delete_forever_rounded,
                      label: s.deletePermanentButton,
                      color: Colors.redAccent,
                      onPressed: _isBusy ? null : _deleteVideo,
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

  Widget _buildPlayerArea(AppStrings s) {
    if (_isInitializing) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: Colors.white),
            const SizedBox(height: 14),
            Text(
              s.loadingEncryptedVideo,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ),
      );
    }

    if (_playError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.videocam_off_outlined,
                color: Colors.redAccent,
                size: 52,
              ),
              const SizedBox(height: 12),
              Text(
                s.videoPlayError(_playError!),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _initializePlayer,
                icon: const Icon(Icons.refresh),
                label: Text(s.retry),
              ),
            ],
          ),
        ),
      );
    }

    final ChewieController? chewie = _chewieController;
    if (chewie == null) {
      return const SizedBox.shrink();
    }

    return Center(child: Chewie(controller: chewie));
  }
}

class _VideoActionButton extends StatelessWidget {
  const _VideoActionButton({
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
