import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/services/locale_service.dart';
import 'package:kurs_converter/services/vault_storage_service.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:kurs_converter/widgets/vault_item_actions_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_manager/photo_manager.dart';

enum VaultAddAction {
  importMedia,
  backupGalleryAlbum,
  createAlbum,
}

enum _DuplicateDecision {
  skipDuplicates,
  importAllAnyway,
  deleteExistingOriginals,
  cancel,
}

/// Unified bottom sheet opened from the Vault `+` FAB so the header stays
/// completely clean while giving 1-tap access to Import Media, Backup Gallery
/// Album, and Create New Album.
Future<VaultAddAction?> showVaultAddActionsSheet(
  BuildContext context, {
  required bool showCreateAlbum,
  AppLanguage? language,
}) {
  final s = language != null ? AppStrings(language) : context.s;
  return showModalBottomSheet<VaultAddAction>(
    context: context,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      key: const Key('vault_add_actions_sheet'),
      child: Padding(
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
                  const Icon(
                    Icons.add_circle_outline_rounded,
                    color: AppTheme.primaryBlue,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    s.addToVaultSheetTitle,
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 16),
            ListTile(
              key: const Key('fab_action_import_media'),
              leading: const CircleAvatar(
                backgroundColor: AppTheme.surfaceSoftBlue,
                child: Icon(
                  Icons.photo_library_outlined,
                  color: AppTheme.primaryBlue,
                ),
              ),
              title: Text(
                s.fabImportMediaTitle,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(s.fabImportMediaSubtitle),
              onTap: () => Navigator.of(ctx).pop(VaultAddAction.importMedia),
            ),
            ListTile(
              key: const Key('fab_action_backup_album'),
              leading: const CircleAvatar(
                backgroundColor: AppTheme.surfaceSoftBlue,
                child: Icon(
                  Icons.backup_outlined,
                  color: AppTheme.primaryBlue,
                ),
              ),
              title: Text(
                s.fabBackupAlbumTitle,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(s.fabBackupAlbumSubtitle),
              onTap: () =>
                  Navigator.of(ctx).pop(VaultAddAction.backupGalleryAlbum),
            ),
            if (showCreateAlbum)
              ListTile(
                key: const Key('fab_action_create_album'),
                leading: const CircleAvatar(
                  backgroundColor: AppTheme.surfaceSoftBlue,
                  child: Icon(
                    Icons.create_new_folder_outlined,
                    color: AppTheme.primaryBlue,
                  ),
                ),
                title: Text(
                  s.fabCreateAlbumTitle,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(s.fabCreateAlbumSubtitle),
                onTap: () => Navigator.of(ctx).pop(VaultAddAction.createAlbum),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Shared commercial-grade encrypted import orchestrator supporting:
/// 1. Pre-import duplicate detection across the vault with interactive popup
///    ("Skip existing files", "Import all anyway", or "Delete existing originals").
/// 2. Live **Keep screen awake** (`FLAG_KEEP_SCREEN_ON`) switch (enabled by
///    default during backup, always released in `finally`).
/// 3. Graceful mid-backup **Stop** without data corruption.
/// 4. Safe gallery original deletion including already-backed-up skipped items.
Future<bool> runVaultEncryptedImport({
  required BuildContext context,
  required AppServices services,
  required List<AssetEntity> selectedAssets,
  required VaultCategory targetCategory,
  VaultAlbum? targetAlbum,
  String? suggestedAlbumName,
  required Future<void> Function() onVaultChanged,
}) async {
  if (selectedAssets.isEmpty) return false;
  final s = AppStrings(services.localeService.language);

  void showSnack(String msg) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  // Step 1: Scan for duplicates in the vault.
  DuplicateScanResult scan;
  if (selectedAssets.length >= 25) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(color: AppTheme.primaryBlue),
              const SizedBox(width: 16),
              Expanded(child: Text(s.checkingDuplicatesMessage)),
            ],
          ),
        ),
      ),
    );
    try {
      scan = await services.vaultStorageService.detectDuplicateAssets(
        selectedAssets,
      );
    } finally {
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }
  } else {
    scan = await services.vaultStorageService.detectDuplicateAssets(
      selectedAssets,
    );
  }

  if (!context.mounted) return false;

  List<AssetEntity> assetsToImport = selectedAssets;
  List<String> skippedDuplicateSourceIds = const <String>[];

  // Step 2: Warn user if duplicates exist.
  if (scan.hasDuplicates) {
    final decision = await _showDuplicateWarningDialog(
      context,
      s: s,
      scan: scan,
    );
    if (!context.mounted || decision == null || decision == _DuplicateDecision.cancel) {
      return false;
    }

    switch (decision) {
      case _DuplicateDecision.skipDuplicates:
        if (scan.uniqueAssets.isEmpty) {
          return false;
        }
        assetsToImport = scan.uniqueAssets;
        skippedDuplicateSourceIds = scan.duplicateSourceAssetIds;
      case _DuplicateDecision.importAllAnyway:
        assetsToImport = selectedAssets;
        skippedDuplicateSourceIds = const <String>[];
      case _DuplicateDecision.deleteExistingOriginals:
        if (scan.duplicateSourceAssetIds.isNotEmpty) {
          await _promptDeleteOriginals(
            context: context,
            services: services,
            s: s,
            newlyImportedCount: 0,
            skippedExistingCount: scan.duplicateSourceAssetIds.length,
            assetIdsToDelete: scan.duplicateSourceAssetIds,
            showSnack: showSnack,
          );
        }
        return false;
      case _DuplicateDecision.cancel:
        return false;
    }
  }

  // Resolve/create target Vault Album only when we are actually importing files.
  VaultAlbum? resolvedAlbum = targetAlbum;
  if (resolvedAlbum == null &&
      suggestedAlbumName != null &&
      suggestedAlbumName.trim().isNotEmpty) {
    resolvedAlbum = await services.vaultStorageService.findOrCreateAlbum(
      name: suggestedAlbumName.trim(),
      category: targetCategory,
    );
    if (!context.mounted) return false;
  }

  // Step 3: Encrypt & import with Keep Screen Awake ON by default + live toggle + Stop.
  final progressNotifier = ValueNotifier<({int done, int total})>(
    (done: 0, total: assetsToImport.length),
  );
  final cancelRequestedNotifier = ValueNotifier<bool>(false);

  await services.screenWakeService.setKeepScreenOn(true);
  if (!context.mounted) {
    await services.screenWakeService.setKeepScreenOn(false);
    progressNotifier.dispose();
    cancelRequestedNotifier.dispose();
    return false;
  }

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ImportProgressDialog(
      strings: s,
      services: services,
      progressNotifier: progressNotifier,
      cancelRequestedNotifier: cancelRequestedNotifier,
    ),
  );

  ImportResult? result;
  Object? importError;
  try {
    result = await services.vaultStorageService.importAssets(
      assets: assetsToImport,
      category: targetCategory,
      albumId: resolvedAlbum?.id,
      onProgress: (done, total) {
        progressNotifier.value = (done: done, total: total);
      },
      isCancelled: () => cancelRequestedNotifier.value,
    );
  } catch (e) {
    importError = e;
  } finally {
    await services.screenWakeService.setKeepScreenOn(false);
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }
  }

  if (!context.mounted) return false;

  if (importError != null || result == null) {
    showSnack(s.importErrorDetail(importError ?? ''));
    return false;
  }

  await onVaultChanged();
  if (!context.mounted) return true;

  final importedCount = result.importedItems.length;
  if (result.cancelled) {
    showSnack(s.backupStoppedSummary(importedCount, assetsToImport.length));
  } else if (importedCount == 0) {
    showSnack(s.noFilesImported);
    return false;
  } else if (resolvedAlbum != null) {
    showSnack(
      result.failedCount > 0
          ? s.importedToAlbumWithFailures(
              importedCount,
              resolvedAlbum.name,
              result.failedCount,
            )
          : s.importedToAlbumSuccess(importedCount, resolvedAlbum.name),
    );
  } else if (result.failedCount > 0) {
    showSnack(
      s.importedWithFailures(importedCount, targetCategory, result.failedCount),
    );
  } else {
    showSnack(s.importedToCategory(importedCount, targetCategory));
  }

  final combinedDeleteIds = <String>{
    ...result.sourceAssetIds,
    ...skippedDuplicateSourceIds,
  }.toList(growable: false);

  if (combinedDeleteIds.isNotEmpty) {
    await _promptDeleteOriginals(
      context: context,
      services: services,
      s: s,
      newlyImportedCount: result.sourceAssetIds.length,
      skippedExistingCount: skippedDuplicateSourceIds.length,
      assetIdsToDelete: combinedDeleteIds,
      showSnack: showSnack,
    );
    if (context.mounted) {
      await onVaultChanged();
    }
  }

  return true;
}

Future<_DuplicateDecision?> _showDuplicateWarningDialog(
  BuildContext context, {
  required AppStrings s,
  required DuplicateScanResult scan,
}) {
  final int dupCount = scan.duplicateAssets.length;
  final int newCount = scan.uniqueAssets.length;
  final int totalCount = scan.totalCount;

  return showDialog<_DuplicateDecision>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      key: const Key('duplicate_warning_dialog'),
      title: Row(
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: Colors.orange,
            size: 26,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(s.duplicateWarningTitle)),
        ],
      ),
      content: Text(
        scan.allDuplicates
            ? s.duplicateAllBody(dupCount)
            : s.duplicatePartialBody(dupCount, newCount),
      ),
      actionsAlignment: MainAxisAlignment.end,
      actionsOverflowAlignment: OverflowBarAlignment.end,
      actionsOverflowButtonSpacing: 8,
      actions: [
        if (scan.allDuplicates && scan.duplicateSourceAssetIds.isNotEmpty)
          FilledButton.icon(
            key: const Key('duplicate_delete_originals_button'),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () =>
                Navigator.of(ctx).pop(_DuplicateDecision.deleteExistingOriginals),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: Text(
              s.deleteAlreadyBackedUpOriginalsButton(
                scan.duplicateSourceAssetIds.length,
              ),
            ),
          ),
        if (!scan.allDuplicates)
          FilledButton(
            key: const Key('duplicate_skip_button'),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.primaryBlue,
            ),
            onPressed: () =>
                Navigator.of(ctx).pop(_DuplicateDecision.skipDuplicates),
            child: Text(s.skipExistingImportNewButton(newCount)),
          )
        else
          FilledButton(
            key: const Key('duplicate_skip_button'),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.primaryBlue,
            ),
            onPressed: () =>
                Navigator.of(ctx).pop(_DuplicateDecision.skipDuplicates),
            child: Text(s.skipExistingCloseButton),
          ),
        OutlinedButton(
          key: const Key('duplicate_import_all_button'),
          onPressed: () =>
              Navigator.of(ctx).pop(_DuplicateDecision.importAllAnyway),
          child: Text(s.importAllAnywayButton(totalCount)),
        ),
        TextButton(
          key: const Key('duplicate_cancel_button'),
          onPressed: () => Navigator.of(ctx).pop(_DuplicateDecision.cancel),
          child: Text(s.cancel),
        ),
      ],
    ),
  );
}

Future<void> _promptDeleteOriginals({
  required BuildContext context,
  required AppServices services,
  required AppStrings s,
  required int newlyImportedCount,
  required int skippedExistingCount,
  required List<String> assetIdsToDelete,
  required void Function(String msg) showSnack,
}) async {
  final shouldDelete = await showDeleteOriginalAssetsDialog(
    context,
    count: assetIdsToDelete.length,
    newlyImportedCount: newlyImportedCount,
    skippedExistingCount: skippedExistingCount,
    language: services.localeService.language,
  );
  if (!context.mounted || !shouldDelete) return;

  try {
    final deleted = await services.autoLockService.runWithAutoLockSuppressed(
      () => services.vaultStorageService.deleteOriginalAssets(assetIdsToDelete),
    );
    if (!context.mounted) return;
    showSnack(
      deleted ? s.originalsDeletedSuccess : s.originalsDeleteCancelled,
    );
  } catch (e) {
    if (!context.mounted) return;
    showSnack(s.deleteOriginalsError(e));
  }
}

class _ImportProgressDialog extends StatefulWidget {
  const _ImportProgressDialog({
    required this.strings,
    required this.services,
    required this.progressNotifier,
    required this.cancelRequestedNotifier,
  });

  final AppStrings strings;
  final AppServices services;
  final ValueNotifier<({int done, int total})> progressNotifier;
  final ValueNotifier<bool> cancelRequestedNotifier;

  @override
  State<_ImportProgressDialog> createState() => _ImportProgressDialogState();
}

class _ImportProgressDialogState extends State<_ImportProgressDialog> {
  bool _keepAwake = true;

  @override
  void dispose() {
    widget.progressNotifier.dispose();
    widget.cancelRequestedNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return PopScope(
      canPop: false,
      child: AlertDialog(
        key: const Key('import_progress_dialog'),
        title: Text(s.importingMediaTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ValueListenableBuilder<({int done, int total})>(
              valueListenable: widget.progressNotifier,
              builder: (_, progress, _) {
                final double fraction = progress.total > 0
                    ? (progress.done / progress.total).clamp(0.0, 1.0)
                    : 0.0;
                final int percent = (fraction * 100).round();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.encryptingProgressDetail(
                              progress.done,
                              progress.total,
                            ),
                          ),
                        ),
                        Text(
                          '$percent%',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primaryBlue,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      value: fraction,
                      color: AppTheme.primaryBlue,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            Material(
              color: AppTheme.surfaceSoftBlue,
              borderRadius: BorderRadius.circular(10),
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile(
                key: const Key('keep_screen_awake_toggle'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                activeThumbColor: AppTheme.primaryBlue,
                title: Text(
                  s.keepScreenAwakeLabel,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  s.keepScreenAwakeSubtitle,
                  style: const TextStyle(fontSize: 11.5),
                ),
                value: _keepAwake,
                onChanged: (value) async {
                  setState(() => _keepAwake = value);
                  await widget.services.screenWakeService.setKeepScreenOn(
                    value,
                  );
                },
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: widget.cancelRequestedNotifier,
              builder: (_, stopping, _) {
                if (!stopping) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    s.stoppingBackupHint,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.orange,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: widget.cancelRequestedNotifier,
            builder: (_, stopping, _) => TextButton(
              key: const Key('stop_backup_button'),
              onPressed: stopping
                  ? null
                  : () {
                      widget.cancelRequestedNotifier.value = true;
                    },
              child: Text(
                s.stopBackupButton,
                style: TextStyle(
                  color: stopping ? Colors.grey : Colors.redAccent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
