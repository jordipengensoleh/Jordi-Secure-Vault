import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_file_item.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:photo_view/photo_view.dart';

/// Built-in encrypted file previewer supporting:
/// - **PDF**: native Android `PdfRenderer` page-by-page viewer (auto-cleans temp)
/// - **Text / CSV / JSON / Markdown / XML / Log**: in-RAM decrypted viewer
/// - **Images**: in-RAM `PhotoView` pinch-to-zoom
/// - **Office / Archives / Other**: encrypted file summary + 1-tap restore
class DocumentViewerScreen extends StatefulWidget {
  const DocumentViewerScreen({
    super.key,
    required this.services,
    required this.item,
    this.exportSubFolder = '',
  });

  final AppServices services;
  final VaultFileItem item;
  final String exportSubFolder;

  @override
  State<DocumentViewerScreen> createState() => _DocumentViewerScreenState();
}

class _DocumentViewerScreenState extends State<DocumentViewerScreen> {
  bool _isLoading = true;
  bool _isBusy = false;
  String? _error;

  // Text preview state
  String? _textContent;

  // Image preview state
  Uint8List? _imageBytes;

  // PDF preview state
  File? _tempPdfFile;
  int _pdfPageCount = 0;
  int _currentPdfPage = 0;
  Uint8List? _currentPdfPagePng;

  AppStrings get _s => AppStrings(widget.services.localeService.language);

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  @override
  void dispose() {
    final temp = _tempPdfFile;
    _tempPdfFile = null;
    if (temp != null) {
      unawaited(temp.delete().catchError((Object _) => temp));
    }
    unawaited(widget.services.fileVaultService.cleanupPreviewCache());
    super.dispose();
  }

  Future<void> _loadPreview() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      switch (widget.item.fileKind) {
        case VaultFileKind.pdf:
          final pdfFile = await widget.services.fileVaultService
              .materializeSecurePdfPreview(widget.item);
          if (!mounted) {
            unawaited(pdfFile.delete().catchError((Object _) => pdfFile));
            return;
          }
          _tempPdfFile = pdfFile;
          final pageCount = await widget.services.fileVaultService.platform
              .getPdfPageCount(pdfFile.path);
          if (!mounted) return;
          _pdfPageCount = pageCount;
          if (pageCount > 0) {
            await _renderPdfPage(0);
          }
          if (mounted) {
            setState(() => _isLoading = false);
          }
        case VaultFileKind.text:
          final bytes = await widget.services.fileVaultService.readFileBytes(
            widget.item,
          );
          if (!mounted) return;
          setState(() {
            _textContent = utf8.decode(bytes, allowMalformed: true);
            _isLoading = false;
          });
        case VaultFileKind.image:
          final bytes = await widget.services.fileVaultService.readFileBytes(
            widget.item,
          );
          if (!mounted) return;
          setState(() {
            _imageBytes = bytes;
            _isLoading = false;
          });
        case VaultFileKind.doc:
        case VaultFileKind.xls:
        case VaultFileKind.ppt:
        case VaultFileKind.video:
        case VaultFileKind.archive:
        case VaultFileKind.other:
          if (mounted) {
            setState(() => _isLoading = false);
          }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = _s.documentPreviewError;
      });
    }
  }

  Future<void> _renderPdfPage(int pageIndex) async {
    final pdfFile = _tempPdfFile;
    if (pdfFile == null || pageIndex < 0 || pageIndex >= _pdfPageCount) return;
    setState(() => _isBusy = true);
    try {
      final png = await widget.services.fileVaultService.platform.renderPdfPage(
        pdfPath: pdfFile.path,
        pageIndex: pageIndex,
      );
      if (!mounted) return;
      setState(() {
        _currentPdfPage = pageIndex;
        _currentPdfPagePng = png;
        _isBusy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isBusy = false);
    }
  }

  Future<void> _restoreFile() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      final dest = await widget.services.fileVaultService.exportFileToDevice(
        widget.item,
        subFolder: widget.exportSubFolder,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(_s.documentRestoredSuccess(dest))),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_s.exportFailed(e))),
      );
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _deleteFile() async {
    if (_isBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_s.deletePermanentTitle),
        content: Text(_s.deletePermanentBody(widget.item.originalName)),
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
    await widget.services.fileVaultService.deleteFilePermanently(widget.item);
    if (!mounted) return;
    Navigator.of(context).pop<bool>(true);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final sizeLabel = VaultStorageStats.formatBytes(
      widget.item.originalSizeBytes,
    );

    return Scaffold(
      backgroundColor: const Color(0xFF0E1624),
      appBar: AppBar(
        backgroundColor: AppTheme.primaryBlue,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.item.originalName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            Text(
              '${widget.item.extension.isEmpty ? widget.item.fileKind.name.toUpperCase() : widget.item.extension} • $sizeLabel',
              style: const TextStyle(fontSize: 11.5, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const Key('doc_viewer_restore_button'),
            tooltip: s.restoreDocumentAction,
            icon: const Icon(Icons.restore_rounded),
            onPressed: _isBusy ? null : _restoreFile,
          ),
          IconButton(
            key: const Key('doc_viewer_delete_button'),
            tooltip: s.deletePermanentButton,
            icon: const Icon(Icons.delete_forever_rounded),
            onPressed: _isBusy ? null : _deleteFile,
          ),
        ],
      ),
      body: Stack(
        children: [
          _buildPreviewContent(s),
          if (_isBusy)
            const Positioned.fill(
              child: ColoredBox(
                color: Colors.black38,
                child: Center(
                  child: CircularProgressIndicator(color: Colors.white),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPreviewContent(AppStrings s) {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(color: Colors.white),
            const SizedBox(height: 12),
            Text(
              s.loadingDocumentPreview,
              style: const TextStyle(color: Colors.white70),
            ),
          ],
        ),
      );
    }

    if (_error != null) {
      return _buildUnsupportedOrErrorCard(s, title: _error!);
    }

    if (widget.item.fileKind == VaultFileKind.text && _textContent != null) {
      return Container(
        key: const Key('doc_viewer_text_content'),
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: SelectableText(
            _textContent!,
            style: const TextStyle(
              color: Colors.white,
              fontFamily: 'monospace',
              fontSize: 13.5,
              height: 1.5,
            ),
          ),
        ),
      );
    }

    if (widget.item.fileKind == VaultFileKind.image && _imageBytes != null) {
      return PhotoView(
        imageProvider: MemoryImage(_imageBytes!),
        backgroundDecoration: const BoxDecoration(color: Colors.black),
        minScale: PhotoViewComputedScale.contained,
        maxScale: PhotoViewComputedScale.covered * 4.0,
      );
    }

    if (widget.item.fileKind == VaultFileKind.pdf &&
        _pdfPageCount > 0 &&
        _currentPdfPagePng != null) {
      return Column(
        children: [
          Expanded(
            child: PhotoView(
              key: Key('pdf_page_view_$_currentPdfPage'),
              imageProvider: MemoryImage(_currentPdfPagePng!),
              backgroundDecoration: const BoxDecoration(
                color: Color(0xFF0E1624),
              ),
              minScale: PhotoViewComputedScale.contained,
              maxScale: PhotoViewComputedScale.covered * 3.5,
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              color: const Color(0xFF162238),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left_rounded, color: Colors.white),
                    onPressed: _currentPdfPage > 0
                        ? () => _renderPdfPage(_currentPdfPage - 1)
                        : null,
                  ),
                  Text(
                    s.pdfPageIndicator(_currentPdfPage + 1, _pdfPageCount),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right_rounded, color: Colors.white),
                    onPressed: _currentPdfPage < _pdfPageCount - 1
                        ? () => _renderPdfPage(_currentPdfPage + 1)
                        : null,
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return _buildUnsupportedOrErrorCard(
      s,
      title: s.previewNotSupportedTitle,
      subtitle: s.previewNotSupportedBody,
    );
  }

  Widget _buildUnsupportedOrErrorCard(
    AppStrings s, {
    required String title,
    String? subtitle,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: AppTheme.primaryBlue.withValues(alpha: 0.2),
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
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 10),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 13.5,
                  height: 1.5,
                ),
              ),
            ],
            const SizedBox(height: 22),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primaryBlue,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
              ),
              onPressed: _restoreFile,
              icon: const Icon(Icons.restore_rounded, size: 18),
              label: Text(s.restoreDocumentAction),
            ),
          ],
        ),
      ),
    );
  }
}
