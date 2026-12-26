import 'dart:typed_data';

import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/hidden_app_item.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Searchable multi-select picker listing installed launchable apps on Android
/// so the user can add apps (e.g., banking/e-wallet apps) to the Hidden Apps vault.
class AppPickerScreen extends StatefulWidget {
  const AppPickerScreen({
    super.key,
    required this.services,
  });

  final AppServices services;

  @override
  State<AppPickerScreen> createState() => _AppPickerScreenState();
}

class _AppPickerScreenState extends State<AppPickerScreen> {
  final TextEditingController _searchController = TextEditingController();
  final Map<String, InstalledAppInfo> _selected = <String, InstalledAppInfo>{};

  List<InstalledAppInfo> _allApps = <InstalledAppInfo>[];
  Set<String> _alreadyInVault = <String>{};
  bool _isLoading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _alreadyInVault = widget.services.hiddenAppsService.entries
        .map((e) => e.packageName)
        .toSet();
    _loadApps();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadApps() async {
    setState(() => _isLoading = true);
    try {
      final apps = await widget.services.hiddenAppsService.listInstalledApps();
      if (!mounted) return;
      setState(() {
        _allApps = apps;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _allApps = <InstalledAppInfo>[];
        _isLoading = false;
      });
    }
  }

  List<InstalledAppInfo> get _filteredApps {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _allApps;
    return _allApps
        .where(
          (app) =>
              app.appName.toLowerCase().contains(q) ||
              app.packageName.toLowerCase().contains(q),
        )
        .toList(growable: false);
  }

  void _toggleApp(InstalledAppInfo app) {
    setState(() {
      if (_selected.containsKey(app.packageName)) {
        _selected.remove(app.packageName);
      } else {
        _selected[app.packageName] = app;
      }
    });
  }

  void _confirmSelection() {
    if (_selected.isEmpty) return;
    Navigator.of(context).pop<List<InstalledAppInfo>>(
      _selected.values.toList(growable: false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings(widget.services.localeService.language);
    final filtered = _filteredApps;

    return Scaffold(
      backgroundColor: const Color(0xFF0E1624),
      appBar: AppBar(
        backgroundColor: AppTheme.primaryBlue,
        foregroundColor: Colors.white,
        title: Text(
          _selected.isEmpty
              ? s.appPickerTitle
              : s.appPickerSelectedTitle(_selected.length),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          if (_selected.isNotEmpty)
            IconButton(
              tooltip: s.clearSelectionTooltip,
              icon: const Icon(Icons.clear_all_rounded),
              onPressed: () => setState(() => _selected.clear()),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: TextField(
              key: const Key('app_picker_search_input'),
              controller: _searchController,
              style: const TextStyle(color: Colors.white),
              onChanged: (value) => setState(() => _query = value),
              decoration: InputDecoration(
                hintText: s.searchAppsHint,
                hintStyle: const TextStyle(color: Colors.white54),
                filled: true,
                fillColor: const Color(0xFF162238),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: Colors.white60,
                ),
                suffixIcon: _query.isNotEmpty
                    ? IconButton(
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white60,
                        ),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _query = '');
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
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(
                    color: Color(0xFF64B5F6),
                    width: 1.5,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: _isLoading
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(color: Colors.white),
                        const SizedBox(height: 14),
                        Text(
                          s.loadingInstalledApps,
                          style: const TextStyle(color: Colors.white70),
                        ),
                      ],
                    ),
                  )
                : filtered.isEmpty
                ? Center(
                    child: Text(
                      s.noAppsFound,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 15,
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      final app = filtered[index];
                      final isSelected = _selected.containsKey(app.packageName);
                      final inVault = _alreadyInVault.contains(app.packageName);

                      return Material(
                        color: isSelected
                            ? AppTheme.primaryBlue.withValues(alpha: 0.24)
                            : const Color(0xFF162238),
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          key: Key('picker_app_${app.packageName}'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _toggleApp(app),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                _AppIconAvatar(iconBytes: app.iconBytes),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              app.appName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                          if (inVault) ...[
                                            const SizedBox(width: 8),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF1E3A5F),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                              child: Text(
                                                s.alreadyInVaultTag,
                                                style: const TextStyle(
                                                  color: Color(0xFF90CAF9),
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        app.packageName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white54,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Checkbox(
                                  value: isSelected,
                                  activeColor: AppTheme.primaryBlue,
                                  checkColor: Colors.white,
                                  side: const BorderSide(color: Colors.white54),
                                  onChanged: (_) => _toggleApp(app),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: const BoxDecoration(
                color: Color(0xFF131F33),
                border: Border(top: BorderSide(color: Color(0xFF233452))),
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('confirm_add_apps_button'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primaryBlue,
                    disabledBackgroundColor: Colors.white12,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: _selected.isEmpty ? null : _confirmSelection,
                  icon: const Icon(Icons.visibility_off_rounded, size: 18),
                  label: Text(
                    _selected.isEmpty
                        ? s.appPickerTitle
                        : s.addSelectedAppsButton(_selected.length),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AppIconAvatar extends StatelessWidget {
  const _AppIconAvatar({required this.iconBytes});

  final Uint8List? iconBytes;

  @override
  Widget build(BuildContext context) {
    if (iconBytes != null && iconBytes!.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.memory(
          iconBytes!,
          width: 42,
          height: 42,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        ),
      );
    }
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: AppTheme.primaryBlue.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(
        Icons.android_rounded,
        color: Color(0xFF64B5F6),
        size: 24,
      ),
    );
  }
}
