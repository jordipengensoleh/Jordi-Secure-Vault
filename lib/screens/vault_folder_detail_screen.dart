import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_file_item.dart';
import 'package:kurs_converter/models/vault_filter_sort.dart';
import 'package:kurs_converter/screens/document_viewer_screen.dart';
import 'package:kurs_converter/screens/documents_vault_screen.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:kurs_converter/widgets/vault_filter_sort_bar.dart';
import 'package:material_ui/material_ui.dart';

/// Displays all encrypted files inside a single [VaultFolder], complete with
/// search, type filtering (Photos, Videos, PDF, DOC, XLS, Other), universal
/// sorting, Select All/Deselect All, adding files, and restoring the entire folder.
class VaultFolderDetailScreen extends StatefulWidget {
  const VaultFolderDetailScreen({
    super.key,
    required this.services,
    required this.folder,
  });

  final AppServices services;
  final VaultFolder folder;

  @override
  State<VaultFolderDetailScreen> createState() =>
      _VaultFolderDetailScreenState();
}

class _VaultFolderDetailScreenState extends State<VaultFolderDetailScreen> {
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _selectedIds = <String>{};

  late VaultFolder _folder;
  List<VaultFileItem> _files = <VaultFileItem>[];
  FolderFileFilter _filter = FolderFileFilter.all;
  VaultSortOrder _sortOrder = VaultSortOrder.dateNewest;
  String _searchQuery = '';
  bool _isLoading = true;
  bool _isBusy = false;
  bool _hasChanges = false;

  AppStrings get _s => AppStrings(widget.services.localeService.language);
  bool get _isSelectionMode => _selectedIds.isNotEmpty;

  List<VaultFileItem> get _visibleFiles =>
      VaultFilterSortEngine.applyFolderFilesFilterAndSort(
        _files,
        filter: _filter,
        sortOrder: _sortOrder,
        searchQuery: _searchQuery,
      );

  @override
  void initState() {
    super.initState();
    _folder = widget.folder;
    widget.services.localeService.addListener(_onLocaleChanged);
    _loadFiles();
  }

  @override
  void dispose() {
    widget.services.localeService.removeListener(_onLocaleChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onLocaleChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadFiles() async {
    setState(() => _isLoading = _files.isEmpty);
    try {
      final list = await widget.services.fileVaultService.listFilesInFolder(
        _folder.id,
      );
      if (!mounted) return;
      setState(() {
        _files = list;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  Future<void> _addFiles() async {
    final picked = await widget.services.autoLockService
        .runWithAutoLockSuppressed(
          () => widget.services.fileVaultService.platform.pickDocuments(),
        );
    if (!mounted || picked.isEmpty) return;

    await widget.services.screenWakeService.setKeepScreenOn(true);
    setState(() => _isBusy = true);
    try {
      final res = await widget.services.fileVaultService.importPickedFiles(
        files: picked,
        folderId: _folder.id,
      );
      if (!mounted) return;
      _hasChanges = true;
      await _loadFiles();
      if (!mounted) return;
      if (res.imported.isNotEmpty) {
        _showSnack(_s.documentsImportedSuccess(res.imported.length));
      }
    } finally {
      await widget.services.screenWakeService.setKeepScreenOn(false);
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _restoreWholeFolder() async {
    if (_files.isEmpty || _isBusy) return;
    setState(() => _isBusy = true);
    var ok = 0;
    for (final file in _files) {
      try {
        await widget.services.fileVaultService.exportFileToDevice(
          file,
          subFolder: _folder.name,
        );
        ok++;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _isBusy = false);
    _showSnack(_s.folderRestoredSuccess(ok, _folder.name));
  }

  Future<void> _openFile(VaultFileItem item) async {
    if (_isSelectionMode) {
      _toggleSelect(item.id);
      return;
    }
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => DocumentViewerScreen(
          services: widget.services,
          item: item,
          exportSubFolder: _folder.name,
        ),
      ),
    );
    if (changed == true && mounted) {
      _hasChanges = true;
      await _loadFiles();
    }
  }

  Future<void> _restoreSingle(VaultFileItem item) async {
    setState(() => _isBusy = true);
    try {
      final dest = await widget.services.fileVaultService.exportFileToDevice(
        item,
        subFolder: _folder.name,
      );
      if (!mounted) return;
      _showSnack(_s.documentRestoredSuccess(dest));
    } catch (e) {
      if (!mounted) return;
      _showSnack(_s.exportFailed(e));
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _deleteSingle(VaultFileItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_s.deletePermanentTitle),
        content: Text(_s.deletePermanentBody(item.originalName)),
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
    await widget.services.fileVaultService.deleteFilePermanently(item);
    _hasChanges = true;
    await _loadFiles();
    if (!mounted) return;
    _showSnack(_s.documentDeletedSuccess);
  }

  Future<void> _batchRestore() async {
    final selected = _visibleFiles
        .where((e) => _selectedIds.contains(e.id))
        .toList();
    if (selected.isEmpty) return;
    setState(() => _isBusy = true);
    var ok = 0;
    for (final item in selected) {
      try {
        await widget.services.fileVaultService.exportFileToDevice(
          item,
          subFolder: _folder.name,
        );
        ok++;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      _selectedIds.clear();
    });
    _showSnack(
      _s.batchExportedResult(
        ok,
        selected.length,
        'Documents/Restored/${_folder.name}',
      ),
    );
  }

  Future<void> _batchDelete() async {
    final selected = _visibleFiles
        .where((e) => _selectedIds.contains(e.id))
        .toList();
    if (selected.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_s.deletePermanentTitle),
        content: Text(_s.deleteMultiplePermanentBody(selected.length)),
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

    setState(() => _isBusy = true);
    var ok = 0;
    for (final item in selected) {
      try {
        await widget.services.fileVaultService.deleteFilePermanently(item);
        ok++;
      } catch (_) {}
    }
    if (!mounted) return;
    _hasChanges = true;
    setState(() {
      _isBusy = false;
      _selectedIds.clear();
    });
    await _loadFiles();
    if (!mounted) return;
    _showSnack(_s.batchDeletedResult(ok, selected.length));
  }

  void _toggleSelect(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _toggleSelectAll(List<VaultFileItem> visible) {
    setState(() {
      if (_selectedIds.length == visible.length) {
        _selectedIds.clear();
      } else {
        _selectedIds
          ..clear()
          ..addAll(visible.map((e) => e.id));
      }
    });
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final visible = _visibleFiles;
    final allSelected =
        visible.isNotEmpty && _selectedIds.length == visible.length;

    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          if (_isSelectionMode) {
            setState(() => _selectedIds.clear());
          } else {
            Navigator.of(context).pop<bool>(_hasChanges);
          }
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0E1624),
        appBar: _isSelectionMode
            ? AppBar(
                backgroundColor: const Color(0xFF102A4C),
                foregroundColor: Colors.white,
                leading: IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: s.deselectAllButton,
                  onPressed: () => setState(() => _selectedIds.clear()),
                ),
                title: Text(s.selectedCountTitle(_selectedIds.length)),
                actions: [
                  IconButton(
                    icon: Icon(
                      allSelected
                          ? Icons.deselect_rounded
                          : Icons.select_all_rounded,
                    ),
                    tooltip:
                        allSelected ? s.deselectAllButton : s.selectAllButton,
                    onPressed: () => _toggleSelectAll(visible),
                  ),
                  IconButton(
                    icon: const Icon(Icons.restore_rounded),
                    tooltip: s.restoreDocumentAction,
                    onPressed: _isBusy ? null : _batchRestore,
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_forever_rounded),
                    tooltip: s.deletePermanentButton,
                    onPressed: _isBusy ? null : _batchDelete,
                  ),
                ],
              )
            : AppBar(
                backgroundColor: AppTheme.primaryBlue,
                foregroundColor: Colors.white,
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => Navigator.of(context).pop<bool>(_hasChanges),
                ),
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _folder.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      s.albumItemCount(_files.length),
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
                actions: [
                  if (_files.isNotEmpty)
                    IconButton(
                      key: const Key('restore_whole_folder_button'),
                      tooltip: s.restoreWholeFolderAction,
                      icon: const Icon(Icons.restore_rounded),
                      onPressed: _isBusy ? null : _restoreWholeFolder,
                    ),
                ],
              ),
        body: Stack(
          children: [
            Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                  child: TextField(
                    controller: _searchController,
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                    onChanged: (v) => setState(() => _searchQuery = v),
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: s.searchFilesInFolderHint,
                      hintStyle: const TextStyle(color: Colors.white54),
                      filled: true,
                      fillColor: const Color(0xFF162238),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        color: Colors.white60,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFF283A5A)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFF283A5A)),
                      ),
                    ),
                  ),
                ),
                VaultFilterSortBar<FolderFileFilter>(
                  language: widget.services.localeService.language,
                  sortOrder: _sortOrder,
                  onSortChanged: (o) => setState(() => _sortOrder = o),
                  sortButtonKey: const Key('folder_files_sort_button'),
                  selectedFilter: _filter,
                  onFilterChanged: (f) => setState(() => _filter = f),
                  filterOptions: <FilterChipOption<FolderFileFilter>>[
                    FilterChipOption(
                      value: FolderFileFilter.all,
                      label: s.filterAll,
                      chipKey: const Key('folder_filter_all'),
                    ),
                    FilterChipOption(
                      value: FolderFileFilter.photos,
                      label: s.filterPhotos,
                      chipKey: const Key('folder_filter_photos'),
                    ),
                    FilterChipOption(
                      value: FolderFileFilter.videos,
                      label: s.filterVideos,
                      chipKey: const Key('folder_filter_videos'),
                    ),
                    const FilterChipOption(
                      value: FolderFileFilter.pdf,
                      label: 'PDF',
                      chipKey: Key('folder_filter_pdf'),
                    ),
                    const FilterChipOption(
                      value: FolderFileFilter.doc,
                      label: 'DOC',
                      chipKey: Key('folder_filter_doc'),
                    ),
                    const FilterChipOption(
                      value: FolderFileFilter.xls,
                      label: 'XLS',
                      chipKey: Key('folder_filter_xls'),
                    ),
                    FilterChipOption(
                      value: FolderFileFilter.other,
                      label: s.filterOtherDocs,
                      chipKey: const Key('folder_filter_other'),
                    ),
                  ],
                ),
                Expanded(
                  child: _isLoading
                      ? const Center(
                          child: CircularProgressIndicator(color: Colors.white),
                        )
                      : _files.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              s.folderFilesEmptyPrompt,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 14.5,
                              ),
                            ),
                          ),
                        )
                      : visible.isEmpty
                      ? Center(
                          child: Text(
                            s.filterNoMatches,
                            style: const TextStyle(color: Colors.white70),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 92),
                          itemCount: visible.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, index) {
                            final item = visible[index];
                            return VaultFileRowCard(
                              key: Key('folder_file_${item.id}'),
                              item: item,
                              selected: _selectedIds.contains(item.id),
                              isSelectionMode: _isSelectionMode,
                              s: s,
                              showRelativePath: true,
                              onTap: () => _openFile(item),
                              onLongPress: () => _toggleSelect(item.id),
                              onRestore: () => _restoreSingle(item),
                              onDelete: () => _deleteSingle(item),
                            );
                          },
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
        floatingActionButton: _isSelectionMode
            ? null
            : FloatingActionButton(
                key: const Key('folder_detail_fab'),
                backgroundColor: AppTheme.primaryBlue,
                foregroundColor: Colors.white,
                tooltip: s.addFilesToFolderAction,
                onPressed: _addFiles,
                child: const Icon(Icons.add),
              ),
      ),
    );
  }
}
