import 'dart:typed_data';

import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/services/locale_service.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:kurs_converter/widgets/vault_media_tile.dart';
import 'package:material_ui/material_ui.dart';

enum DeleteAlbumChoice {
  keepMedia,
  deleteMedia,
}

/// Sentinel result returned when choosing a destination album for vault media.
class VaultAlbumSelection {
  const VaultAlbumSelection({required this.album});

  /// `null` means remove from album (keep in main tab).
  final VaultAlbum? album;
}

/// Shows a dialog to create a new Vault Album or rename an existing one.
Future<String?> showAlbumNameDialog(
  BuildContext context, {
  AppLanguage? language,
  String? initialName,
}) {
  final AppStrings s = language != null ? AppStrings(language) : context.s;
  return showDialog<String>(
    context: context,
    builder: (_) => _AlbumNameDialog(
      strings: s,
      initialName: initialName,
    ),
  );
}

class _AlbumNameDialog extends StatefulWidget {
  const _AlbumNameDialog({
    required this.strings,
    this.initialName,
  });

  final AppStrings strings;
  final String? initialName;

  @override
  State<_AlbumNameDialog> createState() => _AlbumNameDialogState();
}

class _AlbumNameDialogState extends State<_AlbumNameDialog> {
  late final TextEditingController _controller;
  String? _errorText;

  bool get _isRename => widget.initialName != null;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName ?? '');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) {
      setState(() => _errorText = widget.strings.albumNameEmptyError);
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return AlertDialog(
      key: const Key('album_name_dialog'),
      title: Text(
        _isRename ? s.renameAlbumDialogTitle : s.createAlbumDialogTitle,
      ),
      content: TextField(
        key: const Key('album_name_input'),
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(
          labelText: s.albumNameLabel,
          hintText: s.albumNameHint,
          errorText: _errorText,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.cancel),
        ),
        FilledButton(
          key: const Key('album_name_submit_button'),
          style: FilledButton.styleFrom(
            backgroundColor: AppTheme.primaryBlue,
          ),
          onPressed: _submit,
          child: Text(_isRename ? s.saveButton : s.createButton),
        ),
      ],
    );
  }
}

/// Shows a confirmation dialog asking whether to delete only the album container
/// or permanently delete the album together with all its media.
Future<DeleteAlbumChoice?> showDeleteAlbumDialog(
  BuildContext context, {
  required VaultAlbum album,
  required int itemCount,
  AppLanguage? language,
}) {
  final AppStrings s = language != null ? AppStrings(language) : context.s;
  return showDialog<DeleteAlbumChoice>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('delete_album_dialog'),
      title: Text(s.deleteAlbumTitle),
      content: Text(s.deleteAlbumBody(album.name, itemCount)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(s.cancel),
        ),
        OutlinedButton(
          key: const Key('delete_album_keep_media_button'),
          onPressed: () => Navigator.of(ctx).pop(DeleteAlbumChoice.keepMedia),
          child: Text(s.deleteAlbumKeepMediaButton),
        ),
        if (itemCount > 0)
          FilledButton(
            key: const Key('delete_album_and_media_button'),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () =>
                Navigator.of(ctx).pop(DeleteAlbumChoice.deleteMedia),
            child: Text(s.deleteAlbumAndMediaButton),
          ),
      ],
    ),
  );
}

/// Bottom sheet allowing the user to pick an existing Vault Album, create a new
/// one inline, or remove items from their current album.
Future<VaultAlbumSelection?> showChooseVaultAlbumSheet(
  BuildContext context, {
  required List<VaultAlbum> albums,
  String? currentAlbumId,
  required Future<VaultAlbum?> Function() onCreateNewAlbum,
  AppLanguage? language,
}) {
  final AppStrings s = language != null ? AppStrings(language) : context.s;
  return showModalBottomSheet<VaultAlbumSelection>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(ctx).size.height * 0.65,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 12),
              decoration: BoxDecoration(
                color: Colors.grey.shade400,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: Row(
                children: [
                  const Icon(
                    Icons.photo_album_outlined,
                    color: AppTheme.primaryBlue,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      s.chooseAlbumTitle,
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 16),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    key: const Key('choose_album_create_new'),
                    leading: const Icon(
                      Icons.create_new_folder_outlined,
                      color: AppTheme.primaryBlue,
                    ),
                    title: Text(
                      s.createAlbumButton,
                      style: const TextStyle(
                        color: AppTheme.primaryBlue,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: () async {
                      final created = await onCreateNewAlbum();
                      if (created != null && ctx.mounted) {
                        Navigator.of(ctx).pop(
                          VaultAlbumSelection(album: created),
                        );
                      }
                    },
                  ),
                  if (currentAlbumId != null)
                    ListTile(
                      key: const Key('choose_album_none'),
                      leading: const Icon(Icons.folder_off_outlined),
                      title: Text(s.noAlbumOption),
                      onTap: () => Navigator.of(ctx).pop(
                        const VaultAlbumSelection(album: null),
                      ),
                    ),
                  for (final album in albums)
                    ListTile(
                      key: Key('choose_album_option_${album.id}'),
                      leading: Icon(
                        album.id == currentAlbumId
                            ? Icons.check_circle_rounded
                            : Icons.photo_album_rounded,
                        color: album.id == currentAlbumId
                            ? AppTheme.primaryBlue
                            : null,
                      ),
                      title: Text(album.name),
                      subtitle: Text(s.categoryLabel(album.category)),
                      onTap: () => Navigator.of(ctx).pop(
                        VaultAlbumSelection(album: album),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
}

/// Top album strip displayed inside `Pribadi` and `Other` vault tabs with
/// `+ Buat Album`, `Backup Album Galeri`, and horizontal vault album cards.
class VaultAlbumsStrip extends StatelessWidget {
  const VaultAlbumsStrip({
    super.key,
    required this.category,
    required this.albums,
    required this.allCategoryItems,
    required this.thumbnailCache,
    required this.loadThumbnail,
    required this.language,
    required this.onCreateAlbum,
    required this.onBackupGalleryAlbum,
    required this.onOpenAlbum,
    required this.onRenameAlbum,
    required this.onDeleteAlbum,
  });

  final VaultCategory category;
  final List<VaultAlbum> albums;
  final List<VaultItem> allCategoryItems;
  final VaultThumbnailMemoryCache thumbnailCache;
  final Future<Uint8List?> Function(VaultItem item) loadThumbnail;
  final AppLanguage language;
  final VoidCallback onCreateAlbum;
  final VoidCallback onBackupGalleryAlbum;
  final ValueChanged<VaultAlbum> onOpenAlbum;
  final ValueChanged<VaultAlbum> onRenameAlbum;
  final ValueChanged<VaultAlbum> onDeleteAlbum;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings(language);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      decoration: const BoxDecoration(
        color: Color(0xFF131F33),
        border: Border(bottom: BorderSide(color: Color(0xFF223350))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: Key('create_album_button_${category.folderName}'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFF3A527A)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  onPressed: onCreateAlbum,
                  icon: const Icon(
                    Icons.create_new_folder_outlined,
                    size: 17,
                    color: Color(0xFF64B5F6),
                  ),
                  label: Text(
                    s.createAlbumButton,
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
                child: FilledButton.icon(
                  key: Key('backup_gallery_album_button_${category.folderName}'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primaryBlue,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  onPressed: onBackupGalleryAlbum,
                  icon: const Icon(Icons.backup_outlined, size: 17),
                  label: Text(
                    s.backupGalleryAlbumButton,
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
          if (albums.isNotEmpty) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 112,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: albums.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final album = albums[index];
                  final albumItems = allCategoryItems
                      .where((item) => item.albumId == album.id)
                      .toList(growable: false);
                  final coverItem =
                      albumItems.isNotEmpty ? albumItems.first : null;

                  return _VaultAlbumCard(
                    album: album,
                    itemCount: albumItems.length,
                    coverItem: coverItem,
                    thumbnailCache: thumbnailCache,
                    loadThumbnail: loadThumbnail,
                    s: s,
                    onTap: () => onOpenAlbum(album),
                    onRename: () => onRenameAlbum(album),
                    onDelete: () => onDeleteAlbum(album),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _VaultAlbumCard extends StatefulWidget {
  const _VaultAlbumCard({
    required this.album,
    required this.itemCount,
    required this.coverItem,
    required this.thumbnailCache,
    required this.loadThumbnail,
    required this.s,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
  });

  final VaultAlbum album;
  final int itemCount;
  final VaultItem? coverItem;
  final VaultThumbnailMemoryCache thumbnailCache;
  final Future<Uint8List?> Function(VaultItem item) loadThumbnail;
  final AppStrings s;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  State<_VaultAlbumCard> createState() => _VaultAlbumCardState();
}

class _VaultAlbumCardState extends State<_VaultAlbumCard> {
  Uint8List? _coverBytes;

  @override
  void initState() {
    super.initState();
    _loadCover();
  }

  @override
  void didUpdateWidget(covariant _VaultAlbumCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.coverItem?.id != widget.coverItem?.id) {
      _coverBytes = null;
      _loadCover();
    }
  }

  Future<void> _loadCover() async {
    final item = widget.coverItem;
    if (item == null) return;
    final cached = widget.thumbnailCache.get(item.id);
    if (cached != null) {
      if (mounted) {
        setState(() => _coverBytes = cached);
      }
      return;
    }
    try {
      final bytes = await widget.loadThumbnail(item);
      if (!mounted) return;
      if (bytes != null && bytes.isNotEmpty) {
        widget.thumbnailCache.put(item.id, bytes);
        setState(() => _coverBytes = bytes);
      }
    } catch (_) {
      // Fall back to icon placeholder.
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 132,
      child: Material(
        color: const Color(0xFF1B2B46),
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('vault_album_card_${widget.album.id}'),
          onTap: widget.onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_coverBytes != null)
                Image.memory(
                  _coverBytes!,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                )
              else
                Container(
                  color: const Color(0xFF1B2B46),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.only(bottom: 24),
                  child: const Icon(
                    Icons.photo_album_rounded,
                    color: Color(0xFF64B5F6),
                    size: 32,
                  ),
                ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.12),
                        Colors.black.withValues(alpha: 0.82),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 2,
                right: 2,
                child: PopupMenuButton<String>(
                  key: Key('vault_album_menu_${widget.album.id}'),
                  icon: const Icon(
                    Icons.more_vert_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                  color: const Color(0xFF1A2942),
                  padding: EdgeInsets.zero,
                  onSelected: (value) {
                    if (value == 'rename') {
                      widget.onRename();
                    } else if (value == 'delete') {
                      widget.onDelete();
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
                            widget.s.renameAction,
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
                            widget.s.deleteAlbumAction,
                            style: const TextStyle(color: Colors.redAccent),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 8,
                right: 8,
                bottom: 8,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.album.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      widget.s.albumItemCount(widget.itemCount),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
