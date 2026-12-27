import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/vault_file_item.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/services/locale_service.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Vault settings screen ("Pengaturan Brankas" / "Vault Settings"):
/// - Language selector (Bahasa Indonesia / English)
/// - Storage statistics card (Info Penyimpanan / Storage Info)
/// - Secret PIN change form (Ubah PIN Rahasia / Change Secret PIN)
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.services});

  final AppServices services;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _oldPinController = TextEditingController();
  final TextEditingController _newPinController = TextEditingController();
  final TextEditingController _confirmPinController = TextEditingController();

  VaultStorageStats? _stats;
  FileVaultStorageStats _fileStats = const FileVaultStorageStats();
  bool _isLoadingStats = true;
  bool _hasStatsError = false;

  bool _obscureOldPin = true;
  bool _obscureNewPin = true;
  bool _obscureConfirmPin = true;
  bool _isSavingPin = false;
  String? _pinErrorMessage;
  String? _pinSuccessMessage;

  @override
  void initState() {
    super.initState();
    widget.services.localeService.addListener(_onLocaleChanged);
    _loadStorageStats();
  }

  @override
  void dispose() {
    widget.services.localeService.removeListener(_onLocaleChanged);
    _oldPinController.dispose();
    _newPinController.dispose();
    _confirmPinController.dispose();
    super.dispose();
  }

  void _onLocaleChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _loadStorageStats() async {
    setState(() {
      _isLoadingStats = true;
      _hasStatsError = false;
    });
    try {
      final results = await Future.wait<Object>([
        widget.services.vaultStorageService.getStorageStats(),
        widget.services.fileVaultService.getStorageStats(),
      ]);
      if (!mounted) return;
      setState(() {
        _stats = results[0] as VaultStorageStats;
        _fileStats = results[1] as FileVaultStorageStats;
        _isLoadingStats = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _hasStatsError = true;
        _isLoadingStats = false;
      });
    }
  }

  Future<void> _handleChangePin() async {
    if (_isSavingPin) {
      return;
    }

    final s = AppStrings(widget.services.localeService.language);
    final oldPin = _oldPinController.text.trim();
    final newPin = _newPinController.text.trim();
    final confirmPin = _confirmPinController.text.trim();

    if (oldPin.isEmpty) {
      setState(() {
        _pinErrorMessage = s.oldPinRequiredError;
        _pinSuccessMessage = null;
      });
      return;
    }

    setState(() {
      _isSavingPin = true;
      _pinErrorMessage = null;
      _pinSuccessMessage = null;
    });

    try {
      final result = await widget.services.pinService.changePin(
        oldPin: oldPin,
        newPin: newPin,
        confirmPin: confirmPin,
      );
      if (!mounted) return;

      if (!result.isValid) {
        setState(() {
          _pinErrorMessage = s.pinErrorMessage(result);
          _pinSuccessMessage = null;
        });
        return;
      }

      _oldPinController.clear();
      _newPinController.clear();
      _confirmPinController.clear();
      FocusScope.of(context).unfocus();

      final successText = s.pinUpdatedSuccess;
      setState(() {
        _pinErrorMessage = null;
        _pinSuccessMessage = successText;
      });

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(successText)));
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pinErrorMessage = s.pinUpdateFailed;
        _pinSuccessMessage = null;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isSavingPin = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings(widget.services.localeService.language);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.settingsTitle),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildLanguageCard(s),
              const SizedBox(height: 20),
              _buildStorageInfoCard(s),
              const SizedBox(height: 20),
              _buildChangePinCard(s),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLanguageCard(AppStrings s) {
    final current = widget.services.localeService.language;
    return Card(
      key: const Key('language_settings_card'),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.translate_rounded,
                  color: AppTheme.primaryBlue,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Text(
                  s.languageCardTitle,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              s.languageCardSubtitle,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: AppLanguage.values.map((lang) {
                final selected = current == lang;
                return Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      right: lang == AppLanguage.id ? 6 : 0,
                      left: lang == AppLanguage.en ? 6 : 0,
                    ),
                    child: InkWell(
                      key: Key('lang_option_${lang.code}'),
                      borderRadius: BorderRadius.circular(12),
                      onTap: () =>
                          widget.services.localeService.setLanguage(lang),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? AppTheme.primaryBlue
                              : AppTheme.surfaceBackground,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selected
                                ? AppTheme.primaryBlue
                                : AppTheme.borderColor,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (selected) ...[
                              const Icon(
                                Icons.check_circle_rounded,
                                size: 16,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 6),
                            ],
                            Flexible(
                              child: Text(
                                lang.nativeName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: selected
                                      ? Colors.white
                                      : AppTheme.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStorageInfoCard(AppStrings s) {
    return Card(
      key: const Key('storage_stats_card'),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.storage_rounded,
                  color: AppTheme.primaryBlue,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.storageInfoTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  key: const Key('refresh_storage_button'),
                  tooltip: s.refreshStorageTooltip,
                  onPressed: _isLoadingStats ? null : _loadStorageStats,
                  icon: const Icon(
                    Icons.refresh_rounded,
                    color: AppTheme.primaryBlue,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_isLoadingStats)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_hasStatsError)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.failedToLoadStorage,
                    style: const TextStyle(color: AppTheme.dangerRed),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _loadStorageStats,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(s.retry),
                  ),
                ],
              )
            else if (_stats != null)
              _buildStorageStatsContent(s, _stats!),
          ],
        ),
      ),
    );
  }

  Widget _buildStorageStatsContent(AppStrings s, VaultStorageStats stats) {
    final totalBytes = stats.totalBytes;
    final pribadiFraction = totalBytes > 0
        ? (stats.pribadiBytes / totalBytes).clamp(0.0, 1.0)
        : 0.0;
    final otherFraction = totalBytes > 0
        ? (stats.otherBytes / totalBytes).clamp(0.0, 1.0)
        : 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppTheme.surfaceSoftBlue,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.storageTotalUsageLabel,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      VaultStorageStats.formatBytes(stats.totalBytes),
                      key: const Key('total_storage_size_text'),
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primaryBlue,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.borderColor),
                ),
                child: Column(
                  children: [
                    Text(
                      '${stats.totalItems}',
                      key: const Key('total_items_count_text'),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    Text(
                      s.totalFilesLabel,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          s.categoryDistributionLabel,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Container(
            key: const Key('storage_breakdown_bar'),
            height: 12,
            color: AppTheme.borderColor,
            child: totalBytes > 0
                ? LayoutBuilder(
                    builder: (context, constraints) {
                      final totalWidth = constraints.maxWidth;
                      final pribadiWidth = totalWidth * pribadiFraction;
                      final otherWidth = totalWidth * otherFraction;
                      return Row(
                        children: [
                          if (pribadiWidth > 0)
                            Container(
                              width: pribadiWidth,
                              color: AppTheme.primaryBlue,
                            ),
                          if (otherWidth > 0)
                            Container(
                              width: otherWidth,
                              color: AppTheme.secondaryAccentTeal,
                            ),
                        ],
                      );
                    },
                  )
                : null,
          ),
        ),
        const SizedBox(height: 12),
        _buildCategoryRow(
          color: AppTheme.primaryBlue,
          label: s.categoryFileCount(VaultCategory.pribadi, stats.pribadiItems),
          sizeLabel: VaultStorageStats.formatBytes(stats.pribadiBytes),
        ),
        const SizedBox(height: 8),
        _buildCategoryRow(
          color: AppTheme.secondaryAccentTeal,
          label: s.categoryFileCount(VaultCategory.other, stats.otherItems),
          sizeLabel: VaultStorageStats.formatBytes(stats.otherBytes),
        ),
        if (_fileStats.totalFiles > 0) ...[
          const SizedBox(height: 8),
          _buildCategoryRow(
            color: const Color(0xFFFB923C),
            label:
                '${s.fileVaultSectionLabel} (${_fileStats.totalFiles} file)',
            sizeLabel: VaultStorageStats.formatBytes(_fileStats.totalBytes),
          ),
        ],
        const SizedBox(height: 16),
        const Divider(),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _buildMediaTypeSummaryTile(
                icon: Icons.photo_outlined,
                label: s.photosLabel,
                count: stats.imageCount,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMediaTypeSummaryTile(
                icon: Icons.videocam_outlined,
                label: s.videosLabel,
                count: stats.videoCount,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCategoryRow({
    required Color color,
    required String label,
    required String sizeLabel,
  }) {
    return Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppTheme.textPrimary,
            ),
          ),
        ),
        Text(
          sizeLabel,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppTheme.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildMediaTypeSummaryTile({
    required IconData icon,
    required String label,
    required int count,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.surfaceBackground,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.borderColor),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppTheme.primaryBlue),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondary,
                ),
              ),
              Text(
                '$count',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textPrimary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildChangePinCard(AppStrings s) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.lock_reset_rounded,
                  color: AppTheme.primaryBlue,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Text(
                  s.changePinTitle,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              s.changePinSubtitle,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 18),
            _buildPinField(
              s: s,
              fieldKey: const Key('old_pin_input'),
              controller: _oldPinController,
              label: s.oldPinLabel,
              obscureText: _obscureOldPin,
              textInputAction: TextInputAction.next,
              onToggleObscure: () {
                setState(() {
                  _obscureOldPin = !_obscureOldPin;
                });
              },
            ),
            const SizedBox(height: 14),
            _buildPinField(
              s: s,
              fieldKey: const Key('new_pin_input'),
              controller: _newPinController,
              label: s.newPinLabel,
              obscureText: _obscureNewPin,
              textInputAction: TextInputAction.next,
              onToggleObscure: () {
                setState(() {
                  _obscureNewPin = !_obscureNewPin;
                });
              },
            ),
            const SizedBox(height: 14),
            _buildPinField(
              s: s,
              fieldKey: const Key('confirm_pin_input'),
              controller: _confirmPinController,
              label: s.confirmNewPinLabel,
              obscureText: _obscureConfirmPin,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _handleChangePin(),
              onToggleObscure: () {
                setState(() {
                  _obscureConfirmPin = !_obscureConfirmPin;
                });
              },
            ),
            if (_pinErrorMessage != null) ...[
              const SizedBox(height: 14),
              _buildFeedbackBanner(
                key: const Key('pin_error_banner'),
                message: _pinErrorMessage!,
                isError: true,
              ),
            ],
            if (_pinSuccessMessage != null) ...[
              const SizedBox(height: 14),
              _buildFeedbackBanner(
                key: const Key('pin_success_banner'),
                message: _pinSuccessMessage!,
                isError: false,
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const Key('save_pin_button'),
                onPressed: _isSavingPin ? null : _handleChangePin,
                child: _isSavingPin
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : Text(s.saveNewPinButton),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPinField({
    required AppStrings s,
    required Key fieldKey,
    required TextEditingController controller,
    required String label,
    required bool obscureText,
    required TextInputAction textInputAction,
    required VoidCallback onToggleObscure,
    ValueChanged<String>? onSubmitted,
  }) {
    return TextField(
      key: fieldKey,
      controller: controller,
      obscureText: obscureText,
      keyboardType: TextInputType.number,
      textInputAction: textInputAction,
      onSubmitted: onSubmitted,
      onChanged: (_) {
        if (_pinErrorMessage != null || _pinSuccessMessage != null) {
          setState(() {
            _pinErrorMessage = null;
            _pinSuccessMessage = null;
          });
        }
      },
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: const Icon(
          Icons.pin_outlined,
          color: AppTheme.textSecondary,
        ),
        suffixIcon: IconButton(
          tooltip: s.showHidePinTooltip,
          onPressed: onToggleObscure,
          icon: Icon(
            obscureText
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
            color: AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildFeedbackBanner({
    required Key key,
    required String message,
    required bool isError,
  }) {
    final background = isError
        ? AppTheme.dangerBackground
        : AppTheme.successBackground;
    final foreground = isError ? AppTheme.dangerRed : AppTheme.successGreen;
    final icon = isError
        ? Icons.error_outline_rounded
        : Icons.check_circle_outline_rounded;

    return Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: foreground.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: foreground),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
