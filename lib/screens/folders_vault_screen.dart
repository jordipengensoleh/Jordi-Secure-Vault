import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_file_item.dart';
import 'package:kurs_converter/models/vault_filter_sort.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/screens/vault_folder_detail_screen.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:kurs_converter/widgets/vault_filter_sort_bar.dart';
import 'package:material_ui/material_ui.dart';

/// Encrypted Private Folders Vault module where users can:
/// - **Hide an entire folder from phone storage** (recursively encrypts every
///   file inside via Android SAF + Keep Screen Awake + duplicate check + optional
///   removal of the original folder from File Manager), OR
/// - **Create custom encrypted folders** and manage files inside with full
///   filtering, sorting, and restore.
class FoldersVaultScreen extends StatefulWidget {
  const FoldersVaultScreen({
    super.key,
    required this.services,
  });

  final AppServices services;

  @override
  State<FoldersVaultScreen> createState() => _FoldersVaultScreenState();
}

class _FoldersVaultScreenState extends State<FoldersVaultScreen> {
  List<VaultFolder> _folders = <VaultFolder>[];
  Map<String, ({int count, int bytes})> _metrics =
      <String, ({int count, int bytes})>{};
  VaultSortOrder _sortOrder = VaultSortOrder.dateNewest;
  bool _isLoading = true;
  bool _isBusy = false;

  AppStrings get _s => AppStrings(widget.services.localeService.language);

  List<VaultFolder> get _sortedFolders => VaultFilterSortEngine.sortFolders(
        _folders,
        folderBytesById: <String, int>{
          for (final entry in _metrics.entries) entry.key: entry.value.bytes,
        },
        sortOrder: _sortOrder,
      );

  @override
  void initState() {
    super.initState();
    widget.services.localeService.addListener(_onLocaleChanged);
    _loadFolders();
  }

  @override
  void dispose() {
    widget.services.localeService.removeListener(_onLocaleChanged);
    super.dispose();
  }

  void _onLocaleChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadFolders() async {
    setState(() => _isLoading = _folders.isEmpty);
    try {
      final results = await Future.wait<Object>([
        widget.services.fileVaultService.listFolders(),
        widget.services.fileVaultService.getFolderMetrics(),
      ]);
      if (!mounted) return;
      setState(() {
        _folders = results[0] as List<VaultFolder>;
        _metrics = results[1] as Map<String, ({int count, int bytes})>;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  Future<void> _onFabPressed() async {
    final s = _s;
    final action = await showModalBottomSheet<String>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        key: const Key('folders_add_sheet'),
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
              ListTile(
                key: const Key('fab_hide_device_folder'),
                leading: const CircleAvatar(
                  backgroundColor: AppTheme.surfaceSoftBlue,
                  child: Icon(
                    Icons.drive_folder_upload_rounded,
                    color: AppTheme.primaryBlue,
                  ),
                ),
                title: Text(
                  s.hideDeviceFolderAction,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(s.hideDeviceFolderSubtitle),
                onTap: () => Navigator.of(ctx).pop('hide_device'),
              ),
              ListTile(
                key: const Key('fab_create_private_folder'),
                leading: const CircleAvatar(
                  backgroundColor: AppTheme.surfaceSoftBlue,
                  child: Icon(
                    Icons.create_new_folder_outlined,
                    color: AppTheme.primaryBlue,
                  ),
                ),
                title: Text(
                  s.createPrivateFolderAction,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(s.createPrivateFolderSubtitle),
                onTap: () => Navigator.of(ctx).pop('create'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null) return;

    if (action == 'create') {
      await _createEmptyFolder();
    } else if (action == 'hide_device') {
      await _hideDeviceFolder();
    }
  }

  Future<void> _createEmptyFolder() async {
    final name = await _showFolderNameDialog();
    if (name == null || !mounted) return;
    final created = await widget.services.fileVaultService.createFolder(
      name: name,
    );
    await _loadFolders();
    if (!mounted) return;
    _showSnack(_s.folderCreatedSuccess(created.name));
  }

  Future<void> _hideDeviceFolder() async {
    final pickedFolder = await widget.services.autoLockService
        .runWithAutoLockSuppressed(
          () => widget.services.fileVaultService.platform.pickFolder(),
        );
    if (!mounted || pickedFolder == null) return;

    if (pickedFolder.files.isEmpty) {
      _showSnack(_s.folderPickedEmptyMessage);
      return;
    }

    final vaultFolder = await widget.services.fileVaultService
        .findOrCreateFolder(
          name: pickedFolder.folderName,
          sourceTreeUri: pickedFolder.treeUri,
        );
    if (!mounted) return;

    final scan = await widget.services.fileVaultService.detectDuplicateFiles(
      pickedFolder.files,
      folderId: vaultFolder.id,
    );
    if (!mounted) return;

    var filesToImport = pickedFolder.files;
    if (scan.hasDuplicates) {
      final decision = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('folder_duplicate_dialog'),
          title: Text(_s.duplicateWarningTitle),
          content: Text(
            scan.allDuplicates
                ? _s.duplicateAllBody(scan.duplicateFiles.length)
                : _s.duplicatePartialBody(
                    scan.duplicateFiles.length,
                    scan.uniqueFiles.length,
                  ),
          ),
          actions: [
            if (!scan.allDuplicates)
              FilledButton(
                key: const Key('folder_duplicate_skip_button'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
                ),
                onPressed: () => Navigator.of(ctx).pop('skip'),
                child: Text(
                  _s.skipExistingImportNewButton(scan.uniqueFiles.length),
                ),
              )
            else
              FilledButton(
                key: const Key('folder_duplicate_skip_button'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
                ),
                onPressed: () => Navigator.of(ctx).pop('skip'),
                child: Text(_s.skipExistingCloseButton),
              ),
            OutlinedButton(
              onPressed: () => Navigator.of(ctx).pop('all'),
              child: Text(_s.importAllAnywayButton(scan.totalCount)),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('cancel'),
              child: Text(_s.cancel),
            ),
          ],
        ),
      );
      if (!mounted || decision == null || decision == 'cancel') return;
      if (decision == 'skip') {
        if (scan.uniqueFiles.isEmpty) {
          await _loadFolders();
          return;
        }
        filesToImport = scan.uniqueFiles;
      }
    }

    final progressNotifier = ValueNotifier<({int done, int total})>(
      (done: 0, total: filesToImport.length),
    );
    final cancelNotifier = ValueNotifier<bool>(false);
    await widget.services.screenWakeService.setKeepScreenOn(true);
    if (!mounted) {
      await widget.services.screenWakeService.setKeepScreenOn(false);
      progressNotifier.dispose();
      cancelNotifier.dispose();
      return;
    }

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _FolderImportProgressDialog(
        strings: _s,
        services: widget.services,
        progressNotifier: progressNotifier,
        cancelNotifier: cancelNotifier,
      ),
    );

    ({List<VaultFileItem> imported, List<String> importedUris, int failed, bool cancelled})?
        res;
    try {
      res = await widget.services.fileVaultService.importPickedFiles(
        files: filesToImport,
        folderId: vaultFolder.id,
        onProgress: (done, total) {
          progressNotifier.value = (done: done, total: total);
        },
        isCancelled: () => cancelNotifier.value,
      );
    } finally {
      await widget.services.screenWakeService.setKeepScreenOn(false);
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
    }

    if (!mounted) return;
    await _loadFolders();
    if (!mounted) return;

    if (res.cancelled) {
      _showSnack(
        _s.backupStoppedSummary(res.imported.length, filesToImport.length),
      );
      return;
    }

    if (res.imported.isNotEmpty && pickedFolder.treeUri.isNotEmpty) {
      final shouldDeleteFolder = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          key: const Key('delete_original_folder_dialog'),
          title: Text(_s.deleteOriginalFolderTitle(pickedFolder.folderName)),
          content: Text(
            _s.deleteOriginalFolderBody(
              pickedFolder.folderName,
              pickedFolder.files.length,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(_s.keepOriginalFolderButton),
            ),
            FilledButton(
              key: const Key('confirm_delete_original_folder_button'),
              style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(_s.deleteOriginalFolderButton),
            ),
          ],
        ),
      );
      if (shouldDeleteFolder == true && mounted) {
        final deleted = await widget.services.fileVaultService
            .deleteOriginalDocumentUri(pickedFolder.treeUri);
        if (!mounted) return;
        _showSnack(
          deleted
              ? _s.originalFolderDeletedSuccess
              : _s.originalFolderDeleteFailed,
        );
      }
    }
  }

  Future<void> _openFolder(VaultFolder folder) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => VaultFolderDetailScreen(
          services: widget.services,
          folder: folder,
        ),
      ),
    );
    if (changed == true && mounted) {
      await _loadFolders();
    }
  }

  Future<void> _renameFolder(VaultFolder folder) async {
    final newName = await _showFolderNameDialog(initialName: folder.name);
    if (newName == null || !mounted) return;
    final updated = await widget.services.fileVaultService.renameFolder(
      folder.id,
      newName,
    );
    await _loadFolders();
    if (!mounted) return;
    _showSnack(_s.folderRenamedSuccess(updated.name));
  }

  Future<void> _deleteFolder(VaultFolder folder) async {
    final count = _metrics[folder.id]?.count ?? 0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_s.deleteFolderTitle),
        content: Text(_s.deleteFolderBody(folder.name, count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(_s.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(_s.deletePermanentButton),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await widget.services.fileVaultService.deleteFolder(folder.id);
    await _loadFolders();
    if (!mounted) return;
    _showSnack(_s.folderDeletedSuccess);
  }

  Future<void> _restoreFolder(VaultFolder folder) async {
    setState(() => _isBusy = true);
    try {
      final files = await widget.services.fileVaultService.listFilesInFolder(
        folder.id,
      );
      var ok = 0;
      for (final f in files) {
        try {
          await widget.services.fileVaultService.exportFileToDevice(
            f,
            subFolder: folder.name,
          );
          ok++;
        } catch (_) {}
      }
      if (!mounted) return;
      _showSnack(_s.folderRestoredSuccess(ok, folder.name));
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<String?> _showFolderNameDialog({String? initialName}) {
    return showDialog<String>(
      context: context,
      builder: (_) => _FolderNameDialog(
        strings: _s,
        initialName: initialName,
      ),
    );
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
    final sorted = _sortedFolders;

    return Scaffold(
      backgroundColor: const Color(0xFF0E1624),
      appBar: AppBar(
        backgroundColor: AppTheme.primaryBlue,
        foregroundColor: Colors.white,
        title: Text(
          s.foldersVaultTitle,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: Stack(
        children: [
          Column(
            children: [
              VaultFilterSortBar<Object>(
                language: widget.services.localeService.language,
                sortOrder: _sortOrder,
                onSortChanged: (o) => setState(() => _sortOrder = o),
                sortButtonKey: const Key('folders_sort_button'),
                sortOptions: const <VaultSortOrder>[
                  VaultSortOrder.dateNewest,
                  VaultSortOrder.dateOldest,
                  VaultSortOrder.sizeLargest,
                  VaultSortOrder.sizeSmallest,
                  VaultSortOrder.nameAsc,
                ],
              ),
              Expanded(
                child: _isLoading
                    ? const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      )
                    : sorted.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 82,
                                height: 82,
                                decoration: BoxDecoration(
                                  color: AppTheme.primaryBlue.withValues(
                                    alpha: 0.16,
                                  ),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.folder_outlined,
                                  color: Color(0xFF4ADE80),
                                  size: 40,
                                ),
                              ),
                              const SizedBox(height: 18),
                              Text(
                                s.foldersEmptyTitle,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                s.foldersEmptyBody,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 13.5,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _loadFolders,
                        color: AppTheme.primaryBlue,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 92),
                          itemCount: sorted.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, index) {
                            final folder = sorted[index];
                            final m = _metrics[folder.id] ??
                                (count: 0, bytes: 0);
                            return Material(
                              color: const Color(0xFF162238),
                              borderRadius: BorderRadius.circular(14),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                key: Key('vault_folder_card_${folder.id}'),
                                onTap: () => _openFolder(folder),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: const Color(0xFF253756),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 46,
                                        height: 46,
                                        decoration: BoxDecoration(
                                          color: const Color(
                                            0xFF10B981,
                                          ).withValues(alpha: 0.16),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        child: const Icon(
                                          Icons.folder_rounded,
                                          color: Color(0xFF34D399),
                                          size: 26,
                                        ),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              folder.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              '${s.albumItemCount(m.count)} • ${VaultStorageStats.formatBytes(m.bytes)}',
                                              style: const TextStyle(
                                                color: Colors.white60,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      PopupMenuButton<String>(
                                        icon: const Icon(
                                          Icons.more_vert_rounded,
                                          color: Colors.white70,
                                        ),
                                        color: const Color(0xFF1A2942),
                                        onSelected: (v) {
                                          if (v == 'rename') {
                                            _renameFolder(folder);
                                          } else if (v == 'restore') {
                                            _restoreFolder(folder);
                                          } else if (v == 'delete') {
                                            _deleteFolder(folder);
                                          }
                                        },
                                        itemBuilder: (_) => [
                                          PopupMenuItem(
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
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (m.count > 0)
                                            PopupMenuItem(
                                              value: 'restore',
                                              child: Row(
                                                children: [
                                                  const Icon(
                                                    Icons.restore_rounded,
                                                    size: 18,
                                                    color: Colors.white,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    s.restoreWholeFolderAction,
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          PopupMenuItem(
                                            value: 'delete',
                                            child: Row(
                                              children: [
                                                const Icon(
                                                  Icons.delete_forever_rounded,
                                                  size: 18,
                                                  color: Colors.redAccent,
                                                ),
                                                const SizedBox(width: 8),
                                                Text(
                                                  s.deletePermanentButton,
                                                  style: const TextStyle(
                                                    color: Colors.redAccent,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ],
          ),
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
      floatingActionButton: FloatingActionButton(
        key: const Key('folders_fab'),
        backgroundColor: AppTheme.primaryBlue,
        foregroundColor: Colors.white,
        onPressed: _onFabPressed,
        child: const Icon(Icons.add),
      ),
    );
  }
}

class _FolderNameDialog extends StatefulWidget {
  const _FolderNameDialog({
    required this.strings,
    this.initialName,
  });

  final AppStrings strings;
  final String? initialName;

  @override
  State<_FolderNameDialog> createState() => _FolderNameDialogState();
}

class _FolderNameDialogState extends State<_FolderNameDialog> {
  late final TextEditingController _controller;
  String? _errorText;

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
    final val = _controller.text.trim();
    if (val.isEmpty) {
      setState(() => _errorText = widget.strings.folderNameEmptyError);
      return;
    }
    Navigator.of(context).pop(val);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final isRename = widget.initialName != null;
    return AlertDialog(
      key: const Key('folder_name_dialog'),
      title: Text(
        isRename ? s.renameFolderDialogTitle : s.createFolderDialogTitle,
      ),
      content: TextField(
        key: const Key('folder_name_input'),
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(
          labelText: s.folderNameLabel,
          hintText: s.folderNameHint,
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
          key: const Key('folder_name_submit_button'),
          style: FilledButton.styleFrom(backgroundColor: AppTheme.primaryBlue),
          onPressed: _submit,
          child: Text(isRename ? s.saveButton : s.createButton),
        ),
      ],
    );
  }
}

class _FolderImportProgressDialog extends StatefulWidget {
  const _FolderImportProgressDialog({
    required this.strings,
    required this.services,
    required this.progressNotifier,
    required this.cancelNotifier,
  });

  final AppStrings strings;
  final AppServices services;
  final ValueNotifier<({int done, int total})> progressNotifier;
  final ValueNotifier<bool> cancelNotifier;

  @override
  State<_FolderImportProgressDialog> createState() =>
      _FolderImportProgressDialogState();
}

class _FolderImportProgressDialogState
    extends State<_FolderImportProgressDialog> {
  bool _keepAwake = true;

  @override
  void dispose() {
    widget.progressNotifier.dispose();
    widget.cancelNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(s.importingMediaTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ValueListenableBuilder<({int done, int total})>(
              valueListenable: widget.progressNotifier,
              builder: (_, progress, _) {
                final fraction = progress.total > 0
                    ? (progress.done / progress.total).clamp(0.0, 1.0)
                    : 0.0;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.encryptingProgressDetail(progress.done, progress.total),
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
                value: _keepAwake,
                onChanged: (v) async {
                  setState(() => _keepAwake = v);
                  await widget.services.screenWakeService.setKeepScreenOn(v);
                },
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => widget.cancelNotifier.value = true,
            child: Text(
              s.stopBackupButton,
              style: const TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );
  }
}
