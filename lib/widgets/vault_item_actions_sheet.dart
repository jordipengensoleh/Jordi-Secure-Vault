import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/services/locale_service.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:kurs_converter/widgets/vault_media_tile.dart';
import 'package:material_ui/material_ui.dart';

/// User-selected action for a vault media item.
enum VaultItemAction {
  exportToGallery,
  moveCategory,
  moveToAlbum,
  deletePermanently,
  selectMultiple,
}

/// Returns the complementary category when moving an item between tabs.
VaultCategory oppositeVaultCategory(VaultCategory current) {
  return current == VaultCategory.pribadi
      ? VaultCategory.other
      : VaultCategory.pribadi;
}

/// Returns the public Android destination folder name for an exported item.
String exportDestinationFolder(VaultItem item) {
  return item.mediaType == VaultMediaType.video
      ? 'Movies/Restored'
      : 'Pictures/Restored';
}

/// Bottom sheet presenting management actions for a single [VaultItem].
class VaultItemActionsSheet extends StatelessWidget {
  const VaultItemActionsSheet({
    super.key,
    required this.item,
    this.showSelectMultiple = true,
    this.language,
  });

  final VaultItem item;
  final bool showSelectMultiple;
  final AppLanguage? language;

  @override
  Widget build(BuildContext context) {
    final AppStrings s = language != null ? AppStrings(language!) : context.s;
    final VaultCategory targetCategory = oppositeVaultCategory(item.category);
    final String destinationFolder = exportDestinationFolder(item);
    final bool isVideo = item.mediaType == VaultMediaType.video;
    final String sizeText = VaultStorageStats.formatBytes(
      item.originalSizeBytes,
    );
    final String typeLabel = isVideo ? s.mediaTypeVideo : s.mediaTypePhoto;
    final String metaLine = isVideo && item.durationMs > 0
        ? '$typeLabel • $sizeText • ${formatVaultDuration(Duration(milliseconds: item.durationMs))}'
        : '$typeLabel • $sizeText';

    final Color mutedColor = Theme.of(
      context,
    ).colorScheme.onSurface.withValues(alpha: 0.65);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 12),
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
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      isVideo ? Icons.videocam_rounded : Icons.image_rounded,
                      color: AppTheme.primaryBlue,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.originalName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          metaLine,
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(color: mutedColor),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 20),
            ListTile(
              leading: const Icon(
                Icons.restore_rounded,
                color: AppTheme.primaryBlue,
              ),
              title: Text(s.restoreToGalleryAction),
              subtitle: Text(s.restoreToGallerySubtitle(destinationFolder)),
              onTap: () =>
                  Navigator.of(context).pop(VaultItemAction.exportToGallery),
            ),
            ListTile(
              leading: const Icon(
                Icons.drive_file_move_outline,
                color: AppTheme.primaryBlue,
              ),
              title: Text(s.moveToCategoryAction(targetCategory)),
              subtitle: Text(s.moveToCategorySubtitle(targetCategory)),
              onTap: () =>
                  Navigator.of(context).pop(VaultItemAction.moveCategory),
            ),
            ListTile(
              leading: const Icon(
                Icons.photo_album_outlined,
                color: AppTheme.primaryBlue,
              ),
              title: Text(s.moveToAlbumAction),
              subtitle: Text(s.moveToAlbumSubtitle),
              onTap: () =>
                  Navigator.of(context).pop(VaultItemAction.moveToAlbum),
            ),
            if (showSelectMultiple)
              ListTile(
                leading: const Icon(
                  Icons.checklist_rounded,
                  color: AppTheme.primaryBlue,
                ),
                title: Text(s.selectMultipleAction),
                subtitle: Text(s.selectMultipleSubtitle),
                onTap: () =>
                    Navigator.of(context).pop(VaultItemAction.selectMultiple),
              ),
            ListTile(
              leading: const Icon(
                Icons.delete_forever_rounded,
                color: Colors.redAccent,
              ),
              title: Text(
                s.deletePermanentButton,
                style: const TextStyle(
                  color: Colors.redAccent,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(s.deletePermanentSubtitle),
              onTap: () =>
                  Navigator.of(context).pop(VaultItemAction.deletePermanently),
            ),
          ],
        ),
      ),
    );
  }
}

/// Displays [VaultItemActionsSheet] and returns the chosen [VaultItemAction].
Future<VaultItemAction?> showVaultItemActionsSheet(
  BuildContext context,
  VaultItem item, {
  bool showSelectMultiple = true,
  AppLanguage? language,
}) {
  return showModalBottomSheet<VaultItemAction>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => VaultItemActionsSheet(
      item: item,
      showSelectMultiple: showSelectMultiple,
      language: language,
    ),
  );
}

/// Shows a confirmation dialog before permanently deleting vault media.
Future<bool> showDeleteConfirmationDialog(
  BuildContext context, {
  int count = 1,
  String? itemName,
  AppLanguage? language,
}) async {
  final AppStrings s = language != null ? AppStrings(language) : context.s;
  final String message = count == 1 && itemName != null
      ? s.deletePermanentBody(itemName)
      : s.deleteMultiplePermanentBody(count);

  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.deletePermanentTitle),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(s.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(s.deletePermanentButton),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Shows a confirmation dialog asking whether to delete original public gallery files
/// after they have been safely encrypted and saved in the vault.
Future<bool> showDeleteOriginalAssetsDialog(
  BuildContext context, {
  required int count,
  int newlyImportedCount = 0,
  int skippedExistingCount = 0,
  AppLanguage? language,
}) async {
  final AppStrings s = language != null ? AppStrings(language) : context.s;
  final String body = skippedExistingCount > 0 && newlyImportedCount > 0
      ? s.deleteOriginalWithSkippedBody(
          newlyImportedCount,
          skippedExistingCount,
          count,
        )
      : s.deleteOriginalDialogBody(count);

  final bool? confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(s.deleteOriginalDialogTitle),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(s.leaveInGalleryButton),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(s.deleteOriginalsButton),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
