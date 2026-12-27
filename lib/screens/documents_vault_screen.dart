import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_file_item.dart';
import 'package:kurs_converter/models/vault_filter_sort.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/screens/document_viewer_screen.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:kurs_converter/widgets/vault_filter_sort_bar.dart';
import 'package:material_ui/material_ui.dart';

/// Encrypted Documents Vault supporting PDF, DOC/DOCX, XLS/XLSX, PPT/PPTX,
/// TXT, ZIP, and other sensitive files with format filtering, universal sorting,
/// search, duplicate detection, keep-screen-awake import, and Select All batch tools.
class DocumentsVaultScreen extends StatefulWidget {
  const DocumentsVaultScreen({
    super.key,
    required this.services,
  });

  final AppServices services;

  @override
  State<DocumentsVaultScreen> createState() => _DocumentsVaultScreenState();
}

class _DocumentsVaultScreenState extends State<DocumentsVaultScreen> {
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _selectedIds = <String>{};

  List<VaultFileItem> _documents = <VaultFileItem>[];
  DocumentTypeFilter _filter = DocumentTypeFilter.all;
  VaultSortOrder _sortOrder = VaultSortOrder.dateNewest;
  String _searchQuery = '';
  bool _isLoading = true;
  bool _isBusy = false;

  AppStrings get _s => AppStrings(widget.services.localeService.language);
  bool get _isSelectionMode => _selectedIds.isNotEmpty;

  List<VaultFileItem> get _visibleDocuments =>
      VaultFilterSortEngine.applyDocumentFilterAndSort(
        _documents,
        filter: _filter,
        sortOrder: _sortOrder,
        searchQuery: _searchQuery,
      );

  @override
  void initState() {
    super.initState();
    widget.services.localeService.addListener(_onLocaleChanged);
    _loadDocuments();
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

  Future<void> _loadDocuments() async {
    setState(() => _isLoading = _documents.isEmpty);
    try {
      final docs = await widget.services.fileVaultService.listDocuments();
      if (!mounted) return;
      setState(() {
        _documents = docs;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  Future<void> _importDocuments() async {
    final picked = await widget.services.autoLockService
        .runWithAutoLockSuppressed(
          () => widget.services.fileVaultService.platform.pickDocuments(),
        );
    if (!mounted || picked.isEmpty) return;

    final scan = await widget.services.fileVaultService.detectDuplicateFiles(
      picked,
      folderId: null,
    );
    if (!mounted) return;

    var filesToImport = picked;
    var skippedUris = const <String>[];

    if (scan.hasDuplicates) {
      final choice = await _showDuplicateDialog(scan);
      if (!mounted || choice == null || choice == 'cancel') return;
      if (choice == 'skip') {
        if (scan.uniqueFiles.isEmpty) return;
        filesToImport = scan.uniqueFiles;
        skippedUris = scan.duplicateFiles
            .map((e) => e.uri)
            .where((u) => u.isNotEmpty)
            .toList();
      }
    }

    await widget.services.screenWakeService.setKeepScreenOn(true);
    setState(() => _isBusy = true);

    try {
      final res = await widget.services.fileVaultService.importPickedFiles(
        files: filesToImport,
        folderId: null,
      );
      if (!mounted) return;
      await _loadDocuments();
      if (!mounted) return;

      if (res.imported.isNotEmpty) {
        _showSnack(_s.documentsImportedSuccess(res.imported.length));
      }

      final allUris = <String>{...res.importedUris, ...skippedUris}.toList();
      if (allUris.isNotEmpty) {
        final deleteOriginals = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(_s.deleteOriginalDocsTitle),
            content: Text(_s.deleteOriginalDocsBody(allUris.length)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(_s.keepOriginalsButton),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.redAccent,
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(_s.deleteOriginalsButton),
              ),
            ],
          ),
        );
        if (deleteOriginals == true && mounted) {
          for (final uri in allUris) {
            await widget.services.fileVaultService.deleteOriginalDocumentUri(
              uri,
            );
          }
        }
      }
    } finally {
      await widget.services.screenWakeService.setKeepScreenOn(false);
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<String?> _showDuplicateDialog(FileDuplicateScanResult scan) {
    final s = _s;
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('doc_duplicate_dialog'),
        title: Text(s.duplicateWarningTitle),
        content: Text(
          scan.allDuplicates
              ? s.duplicateAllBody(scan.duplicateFiles.length)
              : s.duplicatePartialBody(
                  scan.duplicateFiles.length,
                  scan.uniqueFiles.length,
                ),
        ),
        actions: [
          if (!scan.allDuplicates)
            FilledButton(
              key: const Key('doc_duplicate_skip_button'),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primaryBlue,
              ),
              onPressed: () => Navigator.of(ctx).pop('skip'),
              child: Text(
                s.skipExistingImportNewButton(scan.uniqueFiles.length),
              ),
            )
          else
            FilledButton(
              key: const Key('doc_duplicate_skip_button'),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primaryBlue,
              ),
              onPressed: () => Navigator.of(ctx).pop('skip'),
              child: Text(s.skipExistingCloseButton),
            ),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop('all'),
            child: Text(s.importAllAnywayButton(scan.totalCount)),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('cancel'),
            child: Text(s.cancel),
          ),
        ],
      ),
    );
  }

  Future<void> _openDocument(VaultFileItem item) async {
    if (_isSelectionMode) {
      _toggleSelect(item.id);
      return;
    }
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => DocumentViewerScreen(
          services: widget.services,
          item: item,
        ),
      ),
    );
    if (changed == true && mounted) {
      await _loadDocuments();
    }
  }

  Future<void> _restoreSingle(VaultFileItem item) async {
    setState(() => _isBusy = true);
    try {
      final dest = await widget.services.fileVaultService.exportFileToDevice(
        item,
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
    await _loadDocuments();
    if (!mounted) return;
    _showSnack(_s.documentDeletedSuccess);
  }

  Future<void> _batchRestore() async {
    final selected = _visibleDocuments
        .where((e) => _selectedIds.contains(e.id))
        .toList();
    if (selected.isEmpty) return;
    setState(() => _isBusy = true);
    var ok = 0;
    for (final item in selected) {
      try {
        await widget.services.fileVaultService.exportFileToDevice(item);
        ok++;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _isBusy = false;
      _selectedIds.clear();
    });
    _showSnack(
      _s.batchExportedResult(ok, selected.length, 'Documents/Restored'),
    );
  }

  Future<void> _batchDelete() async {
    final selected = _visibleDocuments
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
    setState(() {
      _isBusy = false;
      _selectedIds.clear();
    });
    await _loadDocuments();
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

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final visible = _visibleDocuments;
    final allSelected =
        visible.isNotEmpty && _selectedIds.length == visible.length;

    return Scaffold(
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
                  key: const Key('docs_select_all_button'),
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
              title: Text(
                s.documentsVaultTitle,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
      body: Stack(
        children: [
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                child: TextField(
                  key: const Key('documents_search_input'),
                  controller: _searchController,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: s.searchDocumentsHint,
                    hintStyle: const TextStyle(color: Colors.white54),
                    filled: true,
                    fillColor: const Color(0xFF162238),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      color: Colors.white60,
                    ),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Colors.white60,
                            ),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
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
              VaultFilterSortBar<DocumentTypeFilter>(
                language: widget.services.localeService.language,
                sortOrder: _sortOrder,
                onSortChanged: (order) => setState(() => _sortOrder = order),
                sortButtonKey: const Key('documents_sort_button'),
                selectedFilter: _filter,
                onFilterChanged: (f) => setState(() => _filter = f),
                filterOptions: <FilterChipOption<DocumentTypeFilter>>[
                  FilterChipOption(
                    value: DocumentTypeFilter.all,
                    label: s.filterAll,
                    chipKey: const Key('doc_filter_all'),
                  ),
                  const FilterChipOption(
                    value: DocumentTypeFilter.pdf,
                    label: 'PDF',
                    chipKey: Key('doc_filter_pdf'),
                  ),
                  const FilterChipOption(
                    value: DocumentTypeFilter.doc,
                    label: 'DOC',
                    chipKey: Key('doc_filter_doc'),
                  ),
                  const FilterChipOption(
                    value: DocumentTypeFilter.xls,
                    label: 'XLS',
                    chipKey: Key('doc_filter_xls'),
                  ),
                  const FilterChipOption(
                    value: DocumentTypeFilter.ppt,
                    label: 'PPT',
                    chipKey: Key('doc_filter_ppt'),
                  ),
                  FilterChipOption(
                    value: DocumentTypeFilter.other,
                    label: s.filterOtherDocs,
                    chipKey: const Key('doc_filter_other'),
                  ),
                ],
              ),
              Expanded(child: _buildListBody(s, visible)),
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
              key: const Key('documents_fab'),
              backgroundColor: AppTheme.primaryBlue,
              foregroundColor: Colors.white,
              tooltip: s.importDocumentsTooltip,
              onPressed: _importDocuments,
              child: const Icon(Icons.add),
            ),
    );
  }

  Widget _buildListBody(AppStrings s, List<VaultFileItem> visible) {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    if (_documents.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 82,
                height: 82,
                decoration: BoxDecoration(
                  color: AppTheme.primaryBlue.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.description_outlined,
                  color: Color(0xFF64B5F6),
                  size: 40,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                s.documentsEmptyTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                s.documentsEmptyBody,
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
      );
    }

    if (visible.isEmpty) {
      return Center(
        child: Text(
          s.filterNoMatches,
          style: const TextStyle(color: Colors.white70, fontSize: 14),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadDocuments,
      color: AppTheme.primaryBlue,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 92),
        itemCount: visible.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final item = visible[index];
          final selected = _selectedIds.contains(item.id);
          return VaultFileRowCard(
            key: Key('doc_item_${item.id}'),
            item: item,
            selected: selected,
            isSelectionMode: _isSelectionMode,
            s: s,
            onTap: () => _openDocument(item),
            onLongPress: () => _toggleSelect(item.id),
            onRestore: () => _restoreSingle(item),
            onDelete: () => _deleteSingle(item),
          );
        },
      ),
    );
  }
}

/// Reusable dark encrypted-file card shared by DocumentsVaultScreen and
/// VaultFolderDetailScreen.
class VaultFileRowCard extends StatelessWidget {
  const VaultFileRowCard({
    super.key,
    required this.item,
    required this.selected,
    required this.isSelectionMode,
    required this.s,
    required this.onTap,
    required this.onLongPress,
    required this.onRestore,
    required this.onDelete,
    this.showRelativePath = false,
  });

  final VaultFileItem item;
  final bool selected;
  final bool isSelectionMode;
  final AppStrings s;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onRestore;
  final VoidCallback onDelete;
  final bool showRelativePath;

  static ({IconData icon, Color color}) badgeFor(VaultFileKind kind) {
    switch (kind) {
      case VaultFileKind.pdf:
        return (icon: Icons.picture_as_pdf_rounded, color: const Color(0xFFEF4444));
      case VaultFileKind.doc:
        return (icon: Icons.description_rounded, color: const Color(0xFF3B82F6));
      case VaultFileKind.xls:
        return (icon: Icons.table_chart_rounded, color: const Color(0xFF22C55E));
      case VaultFileKind.ppt:
        return (icon: Icons.slideshow_rounded, color: const Color(0xFFF97316));
      case VaultFileKind.text:
        return (icon: Icons.article_outlined, color: const Color(0xFF94A3B8));
      case VaultFileKind.image:
        return (icon: Icons.image_rounded, color: const Color(0xFF38BDF8));
      case VaultFileKind.video:
        return (icon: Icons.videocam_rounded, color: const Color(0xFFA855F7));
      case VaultFileKind.archive:
        return (icon: Icons.folder_zip_rounded, color: const Color(0xFFEAB308));
      case VaultFileKind.other:
        return (icon: Icons.insert_drive_file_rounded, color: const Color(0xFF64748B));
    }
  }

  @override
  Widget build(BuildContext context) {
    final badge = badgeFor(item.fileKind);
    final sizeStr = VaultStorageStats.formatBytes(item.originalSizeBytes);
    final ext = item.extension.isEmpty
        ? item.fileKind.name.toUpperCase()
        : item.extension;
    final local = item.importedAt.toLocal();
    final dateStr =
        '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year}';

    return Material(
      color: selected
          ? AppTheme.primaryBlue.withValues(alpha: 0.25)
          : const Color(0xFF162238),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? AppTheme.primaryBlue
                  : const Color(0xFF253756),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: badge.color.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(badge.icon, color: badge.color, size: 24),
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
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      showRelativePath &&
                              item.relativePath != null &&
                              item.relativePath != item.originalName
                          ? '$ext • $sizeStr • ${item.relativePath}'
                          : '$ext • $sizeStr • $dateStr',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (isSelectionMode)
                Checkbox(
                  value: selected,
                  activeColor: AppTheme.primaryBlue,
                  checkColor: Colors.white,
                  side: const BorderSide(color: Colors.white54),
                  onChanged: (_) => onLongPress(),
                )
              else
                PopupMenuButton<String>(
                  icon: const Icon(
                    Icons.more_vert_rounded,
                    color: Colors.white70,
                  ),
                  color: const Color(0xFF1A2942),
                  onSelected: (value) {
                    if (value == 'open') {
                      onTap();
                    } else if (value == 'restore') {
                      onRestore();
                    } else if (value == 'select') {
                      onLongPress();
                    } else if (value == 'delete') {
                      onDelete();
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem<String>(
                      value: 'open',
                      child: Row(
                        children: [
                          const Icon(
                            Icons.visibility_outlined,
                            size: 18,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            s.openDocumentAction,
                            style: const TextStyle(color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuItem<String>(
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
                            s.restoreDocumentAction,
                            style: const TextStyle(color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'select',
                      child: Row(
                        children: [
                          const Icon(
                            Icons.checklist_rounded,
                            size: 18,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            s.selectMultipleAction,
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
                            Icons.delete_forever_rounded,
                            size: 18,
                            color: Colors.redAccent,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            s.deletePermanentButton,
                            style: const TextStyle(color: Colors.redAccent),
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
  }
}
