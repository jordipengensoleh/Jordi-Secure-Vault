import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/hidden_app_item.dart';
import 'package:kurs_converter/screens/app_picker_screen.dart';
import 'package:kurs_converter/screens/hidden_apps_guide_screen.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:kurs_converter/widgets/hidden_apps_tab.dart';
import 'package:material_ui/material_ui.dart';

/// Dedicated top-level Hidden Apps Vault module opened from the Vault Home Hub.
/// Includes a direct AppBar shortcut to [HiddenAppsGuideScreen].
class HiddenAppsScreen extends StatefulWidget {
  const HiddenAppsScreen({
    super.key,
    required this.services,
  });

  final AppServices services;

  @override
  State<HiddenAppsScreen> createState() => _HiddenAppsScreenState();
}

class _HiddenAppsScreenState extends State<HiddenAppsScreen> {
  AppStrings get _s => AppStrings(widget.services.localeService.language);

  @override
  void initState() {
    super.initState();
    widget.services.localeService.addListener(_onLocaleChanged);
  }

  @override
  void dispose() {
    widget.services.localeService.removeListener(_onLocaleChanged);
    super.dispose();
  }

  void _onLocaleChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _openGuide() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HiddenAppsGuideScreen(services: widget.services),
      ),
    );
  }

  Future<void> _onAddPressed() async {
    final selectedApps = await Navigator.of(context)
        .push<List<InstalledAppInfo>>(
          MaterialPageRoute<List<InstalledAppInfo>>(
            builder: (_) => AppPickerScreen(services: widget.services),
          ),
        );

    if (!mounted || selectedApps == null || selectedApps.isEmpty) return;

    final result = await widget.services.hiddenAppsService.addApps(
      selectedApps,
    );
    if (!mounted) return;

    final message = result.systemHiddenCount > 0
        ? _s.appHiddenBatchSuccess(result.systemHiddenCount)
        : _s.appAddedToListOnly(
            result.addedCount > 0 ? result.addedCount : selectedApps.length,
          );
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    return Scaffold(
      backgroundColor: const Color(0xFF0E1624),
      appBar: AppBar(
        backgroundColor: AppTheme.primaryBlue,
        foregroundColor: Colors.white,
        title: Text(
          s.hiddenAppsScreenTitle,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          TextButton.icon(
            key: const Key('hidden_apps_guide_appbar_button'),
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            onPressed: _openGuide,
            icon: const Icon(Icons.menu_book_rounded, size: 18),
            label: Text(
              s.openHiddenAppsGuideButton,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      body: HiddenAppsTab(services: widget.services),
      floatingActionButton: FloatingActionButton(
        key: const Key('hidden_apps_fab'),
        backgroundColor: AppTheme.primaryBlue,
        foregroundColor: Colors.white,
        tooltip: s.addHiddenAppTooltip,
        onPressed: _onAddPressed,
        child: const Icon(Icons.add),
      ),
    );
  }
}
