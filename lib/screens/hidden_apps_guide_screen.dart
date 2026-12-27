import 'package:flutter/services.dart';
import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Dedicated in-app Setup Guide & How-To screen for hiding apps safely on Android
/// without root (covering Standard/OEM mode, Device Owner ADB setup, 2FA safety
/// tips, and safe uninstall steps).
class HiddenAppsGuideScreen extends StatelessWidget {
  const HiddenAppsGuideScreen({
    super.key,
    required this.services,
  });

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings(services.localeService.language);
    final caps = services.hiddenAppsService.capabilities;

    void copyCommand(String cmd) {
      Clipboard.setData(ClipboardData(text: cmd));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(s.copiedToClipboard)));
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0E1624),
      appBar: AppBar(
        backgroundColor: AppTheme.primaryBlue,
        foregroundColor: Colors.white,
        title: Text(
          s.hiddenAppsGuideTitle,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          _GuideSectionCard(
            icon: Icons.help_outline_rounded,
            accentColor: const Color(0xFF64B5F6),
            title: s.guideOverviewTitle,
            body: s.guideOverviewBody,
          ),
          const SizedBox(height: 12),
          _GuideSectionCard(
            icon: Icons.smartphone_rounded,
            accentColor: const Color(0xFF60A5FA),
            title: s.guideMode1Title,
            body: s.guideMode1Body,
            footer: OutlinedButton.icon(
              key: const Key('guide_open_oem_settings_button'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Color(0xFF3A527A)),
              ),
              onPressed: () =>
                  services.hiddenAppsService.openOemHiddenAppsSettings(),
              icon: const Icon(Icons.settings_applications_rounded, size: 18),
              label: Text(s.oemHideAppsSettingsButton),
            ),
          ),
          const SizedBox(height: 12),
          _GuideSectionCard(
            icon: Icons.verified_user_rounded,
            accentColor: const Color(0xFF4ADE80),
            title: s.guideMode2Title,
            body: s.guideMode2Body,
          ),
          const SizedBox(height: 12),
          _GuideSectionCard(
            icon: Icons.warning_amber_rounded,
            accentColor: const Color(0xFFFBBF24),
            title: s.guide2faWarningTitle,
            body: s.guide2faWarningBody,
          ),
          const SizedBox(height: 12),
          _GuideSectionCard(
            icon: Icons.terminal_rounded,
            accentColor: const Color(0xFF93C5FD),
            title: s.guideStepByStepTitle,
            body: s.guideStepByStepBody,
            footer: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.guideCheckDeviceCmdLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                _CommandCopyTile(
                  command: 'adb devices',
                  copyTooltip: s.copy,
                  onCopy: () => copyCommand('adb devices'),
                ),
                const SizedBox(height: 12),
                Text(
                  s.guideActivateCmdLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                _CommandCopyTile(
                  command: caps.adbSetDeviceOwnerCommand,
                  copyTooltip: s.copy,
                  onCopy: () => copyCommand(caps.adbSetDeviceOwnerCommand),
                ),
                const SizedBox(height: 12),
                Text(
                  s.guideDeactivateCmdLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                _CommandCopyTile(
                  command: caps.adbRemoveDeviceOwnerCommand,
                  copyTooltip: s.copy,
                  onCopy: () => copyCommand(caps.adbRemoveDeviceOwnerCommand),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _GuideSectionCard(
            icon: Icons.delete_sweep_outlined,
            accentColor: const Color(0xFFF87171),
            title: s.guideUninstallTitle,
            body: s.guideUninstallBody,
          ),
        ],
      ),
    );
  }
}

class _GuideSectionCard extends StatelessWidget {
  const _GuideSectionCard({
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.body,
    this.footer,
  });

  final IconData icon;
  final Color accentColor;
  final String title;
  final String body;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF162238),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accentColor.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: accentColor, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 13,
              height: 1.5,
            ),
          ),
          if (footer != null) ...[
            const SizedBox(height: 12),
            footer!,
          ],
        ],
      ),
    );
  }
}

class _CommandCopyTile extends StatelessWidget {
  const _CommandCopyTile({
    required this.command,
    required this.copyTooltip,
    required this.onCopy,
  });

  final String command;
  final String copyTooltip;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1624),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF283A5A)),
      ),
      child: Row(
        children: [
          Expanded(
            child: SelectableText(
              command,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                color: Color(0xFF93C5FD),
              ),
            ),
          ),
          IconButton(
            tooltip: copyTooltip,
            icon: const Icon(
              Icons.copy_rounded,
              size: 18,
              color: Colors.white70,
            ),
            onPressed: onCopy,
          ),
        ],
      ),
    );
  }
}
