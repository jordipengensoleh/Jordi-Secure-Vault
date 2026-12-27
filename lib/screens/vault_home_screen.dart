import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_file_item.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/screens/converter_screen.dart';
import 'package:kurs_converter/screens/documents_vault_screen.dart';
import 'package:kurs_converter/screens/folders_vault_screen.dart';
import 'package:kurs_converter/screens/hidden_apps_screen.dart';
import 'package:kurs_converter/screens/media_picker_screen.dart';
import 'package:kurs_converter/screens/settings_screen.dart';
import 'package:kurs_converter/screens/vault_screen.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Samsung Secure Folder-style encrypted Vault Home Hub shown right after
/// entering the secret PIN on Kurs Converter.
///
/// Hosts four dedicated encrypted privacy modules:
/// - **Gallery** (Photos, Videos, All Media & Custom Albums)
/// - **Documents** (PDF, DOC, XLS, PPT & Archives with filters & built-in preview)
/// - **Folders** (Hide entire device folders or create encrypted private folders)
/// - **Hidden Apps** (Hide apps + full standalone in-app setup guide)
class VaultHomeScreen extends StatefulWidget {
  const VaultHomeScreen({
    super.key,
    required this.services,
    this.galleryAlbumsLoader,
  });

  final AppServices services;
  final GalleryAlbumsLoader? galleryAlbumsLoader;

  @override
  State<VaultHomeScreen> createState() => _VaultHomeScreenState();
}

class _VaultHomeScreenState extends State<VaultHomeScreen> {
  VaultStorageStats _mediaStats = const VaultStorageStats();
  FileVaultStorageStats _fileStats = const FileVaultStorageStats();
  int _hiddenAppsCount = 0;

  AppStrings get _s => AppStrings(widget.services.localeService.language);

  @override
  void initState() {
    super.initState();
    widget.services.localeService.addListener(_onStateChanged);
    widget.services.hiddenAppsService.addListener(_onStateChanged);
    widget.services.fileVaultService.addListener(_onStateChanged);
    _loadSummaries();
  }

  @override
  void dispose() {
    widget.services.localeService.removeListener(_onStateChanged);
    widget.services.hiddenAppsService.removeListener(_onStateChanged);
    widget.services.fileVaultService.removeListener(_onStateChanged);
    super.dispose();
  }

  void _onStateChanged() {
    if (mounted) {
      setState(() {
        _hiddenAppsCount = widget.services.hiddenAppsService.entries.length;
      });
    }
  }

  Future<void> _loadSummaries() async {
    try {
      final results = await Future.wait<Object>([
        widget.services.vaultStorageService.getStorageStats(),
        widget.services.fileVaultService.getStorageStats(),
      ]);
      if (!widget.services.hiddenAppsService.isInitialized) {
        await widget.services.hiddenAppsService.init();
      }
      if (!mounted) return;
      setState(() {
        _mediaStats = results[0] as VaultStorageStats;
        _fileStats = results[1] as FileVaultStorageStats;
        _hiddenAppsCount = widget.services.hiddenAppsService.entries.length;
      });
    } catch (_) {
      // Keep last known summaries.
    }
  }

  Future<void> _lockVault() async {
    widget.services.autoLockService.markLocked();
    try {
      await widget.services.vaultStorageService.stopAllVideoStreams();
      await widget.services.fileVaultService.cleanupPreviewCache();
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ConverterScreen(services: widget.services),
      ),
    );
  }

  Future<void> _openRoute(Widget screen) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => screen),
    );
    if (mounted) {
      await _loadSummaries();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final totalEncryptedFiles = _mediaStats.totalItems + _fileStats.totalFiles;
    final totalEncryptedBytes = _mediaStats.totalBytes + _fileStats.totalBytes;

    return Scaffold(
      backgroundColor: const Color(0xFF0E1624),
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: AppTheme.primaryBlue,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Row(
          children: [
            const Icon(Icons.shield_rounded, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                s.vaultHubTitle,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            key: const Key('hub_lock_button'),
            icon: const Icon(Icons.lock_outline),
            tooltip: s.quickLockTooltip,
            onPressed: _lockVault,
          ),
          IconButton(
            key: const Key('hub_settings_button'),
            icon: const Icon(Icons.settings),
            tooltip: s.settingsTooltip,
            onPressed: () =>
                _openRoute(SettingsScreen(services: widget.services)),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadSummaries,
        color: AppTheme.primaryBlue,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
          children: [
            // Encrypted Vault Overview Header Card
            Container(
              key: const Key('vault_hub_summary_card'),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF1565C0), Color(0xFF0D3B7A)],
                ),
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.28),
                    blurRadius: 12,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.verified_user_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.vaultHubSummaryTitle,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              s.vaultHubSubtitle,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      _SummaryPill(
                        label: s.totalFilesLabel,
                        value: '$totalEncryptedFiles',
                      ),
                      const SizedBox(width: 10),
                      _SummaryPill(
                        label: s.totalSizeLabel,
                        value: VaultStorageStats.formatBytes(
                          totalEncryptedBytes,
                        ),
                      ),
                      const SizedBox(width: 10),
                      _SummaryPill(
                        label: s.hubAppsTitle,
                        value: '$_hiddenAppsCount',
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // 2x2 Samsung Secure Folder-style Module Launcher Grid
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: 1.08,
              children: [
                _HubModuleCard(
                  cardKey: const Key('hub_card_gallery'),
                  icon: Icons.photo_library_rounded,
                  accentColor: const Color(0xFF38BDF8),
                  title: s.hubGalleryTitle,
                  subtitle: s.hubGalleryDesc,
                  badgeCount: s.albumItemCount(_mediaStats.totalItems),
                  onTap: () => _openRoute(
                    VaultScreen(
                      services: widget.services,
                      galleryAlbumsLoader: widget.galleryAlbumsLoader,
                    ),
                  ),
                ),
                _HubModuleCard(
                  cardKey: const Key('hub_card_documents'),
                  icon: Icons.description_rounded,
                  accentColor: const Color(0xFFFB923C),
                  title: s.hubDocumentsTitle,
                  subtitle: s.hubDocumentsDesc,
                  badgeCount: s.albumItemCount(_fileStats.documentsCount),
                  onTap: () => _openRoute(
                    DocumentsVaultScreen(services: widget.services),
                  ),
                ),
                _HubModuleCard(
                  cardKey: const Key('hub_card_folders'),
                  icon: Icons.folder_rounded,
                  accentColor: const Color(0xFF34D399),
                  title: s.hubFoldersTitle,
                  subtitle: s.hubFoldersDesc,
                  badgeCount: s.albumItemCount(_fileStats.foldersCount),
                  onTap: () => _openRoute(
                    FoldersVaultScreen(services: widget.services),
                  ),
                ),
                _HubModuleCard(
                  cardKey: const Key('hub_card_apps'),
                  icon: Icons.apps_rounded,
                  accentColor: const Color(0xFFA78BFA),
                  title: s.hubAppsTitle,
                  subtitle: s.hubAppsDesc,
                  badgeCount: s.albumItemCount(_hiddenAppsCount),
                  onTap: () => _openRoute(
                    HiddenAppsScreen(services: widget.services),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Settings & Security Shortcut Card
            Material(
              color: const Color(0xFF162238),
              borderRadius: BorderRadius.circular(16),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const Key('hub_card_settings'),
                onTap: () =>
                    _openRoute(SettingsScreen(services: widget.services)),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFF253756)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: AppTheme.primaryBlue.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.security_rounded,
                          color: Color(0xFF64B5F6),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.hubSecurityCardTitle,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              s.hubSecurityCardSubtitle,
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Icon(
                        Icons.chevron_right_rounded,
                        color: Colors.white54,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryPill extends StatelessWidget {
  const _SummaryPill({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 10.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _HubModuleCard extends StatelessWidget {
  const _HubModuleCard({
    required this.cardKey,
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.subtitle,
    required this.badgeCount,
    required this.onTap,
  });

  final Key cardKey;
  final IconData icon;
  final Color accentColor;
  final String title;
  final String subtitle;
  final String badgeCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF162238),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: cardKey,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: accentColor.withValues(alpha: 0.28)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(icon, color: accentColor, size: 26),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      badgeCount,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white60,
                  fontSize: 11.5,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
