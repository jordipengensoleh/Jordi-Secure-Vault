import 'dart:async';

import 'package:flutter/services.dart';
import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/hidden_app_item.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// 3rd tab inside the Vault for hiding & launching private apps (e.g. banking
/// or e-wallet apps) with transparent support for both Device Owner mode
/// (true Home Screen removal, no root) and Standard mode.
class HiddenAppsTab extends StatefulWidget {
  const HiddenAppsTab({
    super.key,
    required this.services,
  });

  final AppServices services;

  @override
  State<HiddenAppsTab> createState() => _HiddenAppsTabState();
}

class _HiddenAppsTabState extends State<HiddenAppsTab> {
  @override
  void initState() {
    super.initState();
    widget.services.hiddenAppsService.addListener(_onServiceUpdated);
    widget.services.localeService.addListener(_onServiceUpdated);
    if (!widget.services.hiddenAppsService.isInitialized) {
      unawaited(widget.services.hiddenAppsService.init());
    } else {
      unawaited(widget.services.hiddenAppsService.refreshCapabilities());
    }
  }

  @override
  void dispose() {
    widget.services.hiddenAppsService.removeListener(_onServiceUpdated);
    widget.services.localeService.removeListener(_onServiceUpdated);
    super.dispose();
  }

  void _onServiceUpdated() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _refresh() async {
    await widget.services.hiddenAppsService.refreshCapabilities();
    await widget.services.hiddenAppsService.listInstalledApps();
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _launchApp(HiddenAppEntry entry) async {
    final s = AppStrings(widget.services.localeService.language);
    final result = await widget.services.hiddenAppsService.launchApp(
      entry.packageName,
    );
    if (!mounted) return;
    if (!result.launched) {
      _showSnack(s.launchAppFailed);
    }
  }

  Future<void> _toggleHide(HiddenAppEntry entry, bool hide) async {
    final s = AppStrings(widget.services.localeService.language);
    final result = await widget.services.hiddenAppsService.setAppHidden(
      entry.packageName,
      hidden: hide,
    );
    if (!mounted) return;

    if (result.requiresDeviceOwner) {
      await _showAdbGuideDialog();
      return;
    }

    _showSnack(
      result.isSystemHidden
          ? s.appHiddenSuccess(entry.appName)
          : s.appUnhiddenSuccess(entry.appName),
    );
  }

  Future<void> _removeApp(HiddenAppEntry entry) async {
    final s = AppStrings(widget.services.localeService.language);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.removeHiddenAppConfirmTitle(entry.appName)),
        content: Text(s.removeHiddenAppConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.removeFromVaultAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await widget.services.hiddenAppsService.removeApp(entry.packageName);
    if (!mounted) return;
    _showSnack(s.appRemovedSuccess);
  }

  Future<void> _rehideAll() async {
    final s = AppStrings(widget.services.localeService.language);
    await widget.services.hiddenAppsService.rehideAllApps();
    if (!mounted) return;
    _showSnack(s.rehidAllSuccess);
  }

  Future<void> _openOemSettings() async {
    final s = AppStrings(widget.services.localeService.language);
    final opened =
        await widget.services.hiddenAppsService.openOemHiddenAppsSettings();
    if (!mounted) return;
    if (!opened) {
      _showSnack(s.oemSettingsUnavailable);
    }
  }

  Future<void> _showAdbGuideDialog() async {
    final s = AppStrings(widget.services.localeService.language);
    final caps = widget.services.hiddenAppsService.capabilities;

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.terminal_rounded, color: AppTheme.primaryBlue),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                s.adbGuideTitle,
                style: const TextStyle(fontSize: 17),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(s.adbGuideIntro, style: const TextStyle(fontSize: 13)),
              const SizedBox(height: 12),
              Text(
                s.adbGuideSteps,
                style: const TextStyle(fontSize: 13, height: 1.45),
              ),
              const SizedBox(height: 12),
              Text(
                s.adbCommandLabel,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              _CopyableCommandBox(
                command: caps.adbSetDeviceOwnerCommand,
                copyLabel: s.copy,
                onCopied: () => _showSnack(s.copiedToClipboard),
              ),
              const SizedBox(height: 12),
              Text(
                s.adbRemoveLabel,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              _CopyableCommandBox(
                command: caps.adbRemoveDeviceOwnerCommand,
                copyLabel: s.copy,
                onCopied: () => _showSnack(s.copiedToClipboard),
              ),
              const SizedBox(height: 12),
              Text(
                s.adbGuideNote,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.textSecondary,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.close),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings(widget.services.localeService.language);
    final hiddenService = widget.services.hiddenAppsService;
    final entries = hiddenService.entries;
    final isDeviceOwner = hiddenService.isDeviceOwner;
    final hasAnyVisibleInDeviceOwner =
        isDeviceOwner && entries.any((e) => !e.isSystemHidden);

    return RefreshIndicator(
      color: AppTheme.primaryBlue,
      onRefresh: _refresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 96),
        children: [
          _buildCapabilityCard(
            s: s,
            isDeviceOwner: isDeviceOwner,
            autoRehide: hiddenService.autoRehideOnLock,
            showHideAllButton: hasAnyVisibleInDeviceOwner,
          ),
          const SizedBox(height: 14),
          if (entries.isEmpty)
            _buildEmptyState(s)
          else
            ...entries.map(
              (entry) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _buildAppCard(
                  s: s,
                  entry: entry,
                  isDeviceOwner: isDeviceOwner,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCapabilityCard({
    required AppStrings s,
    required bool isDeviceOwner,
    required bool autoRehide,
    required bool showHideAllButton,
  }) {
    final accentColor = isDeviceOwner
        ? const Color(0xFF4ADE80)
        : const Color(0xFF64B5F6);

    return Container(
      key: const Key('hidden_apps_capability_card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF162238),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: accentColor.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isDeviceOwner
                    ? Icons.verified_user_rounded
                    : Icons.shield_outlined,
                color: accentColor,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isDeviceOwner
                      ? s.hiddenAppsDeviceOwnerActiveTitle
                      : s.hiddenAppsStandardModeTitle,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            isDeviceOwner
                ? s.hiddenAppsDeviceOwnerActiveBody
                : s.hiddenAppsStandardModeBody,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
          if (isDeviceOwner) ...[
            const SizedBox(height: 10),
            Material(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(10),
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile(
                key: const Key('auto_rehide_switch'),
                dense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                title: Text(
                  s.autoRehideOnLockLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  s.autoRehideOnLockSubtitle,
                  style: const TextStyle(color: Colors.white60, fontSize: 11.5),
                ),
                activeThumbColor: const Color(0xFF4ADE80),
                value: autoRehide,
                onChanged: (value) =>
                    widget.services.hiddenAppsService.setAutoRehideOnLock(value),
              ),
            ),
            if (showHideAllButton) ...[
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('rehide_all_apps_button'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primaryBlue,
                  ),
                  onPressed: _rehideAll,
                  icon: const Icon(Icons.visibility_off_rounded, size: 18),
                  label: Text(s.hideAllButton),
                ),
              ),
            ],
          ] else ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  key: const Key('adb_setup_guide_button'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primaryBlue,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  onPressed: _showAdbGuideDialog,
                  icon: const Icon(Icons.terminal_rounded, size: 16),
                  label: Text(
                    s.adbSetupGuideButton,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('oem_hide_settings_button'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFF3A527A)),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  onPressed: _openOemSettings,
                  icon: const Icon(Icons.settings_applications_rounded, size: 16),
                  label: Text(
                    s.oemHideAppsSettingsButton,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyState(AppStrings s) {
    return Container(
      key: const Key('hidden_apps_empty_state'),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 44),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: AppTheme.primaryBlue.withValues(alpha: 0.16),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.app_blocking_outlined,
              color: Color(0xFF64B5F6),
              size: 38,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            s.hiddenAppsEmptyTitle,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            s.hiddenAppsEmptyBody,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 13.5,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAppCard({
    required AppStrings s,
    required HiddenAppEntry entry,
    required bool isDeviceOwner,
  }) {
    final String statusLabel;
    final Color statusColor;
    if (entry.isSystemHidden) {
      statusLabel = s.statusHiddenFromHome;
      statusColor = const Color(0xFF4ADE80);
    } else if (isDeviceOwner) {
      statusLabel = s.statusVisibleOnHome;
      statusColor = const Color(0xFFFBBF24);
    } else {
      statusLabel = s.statusPrivateListOnly;
      statusColor = const Color(0xFF90CAF9);
    }

    return Container(
      key: Key('hidden_app_tile_${entry.packageName}'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF162238),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF253756)),
      ),
      child: Row(
        children: [
          _EntryIcon(iconBytes: entry.iconBytes),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.appName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  entry.packageName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        statusLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: statusColor,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            key: Key('launch_app_${entry.packageName}'),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.primaryBlue,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              minimumSize: const Size(0, 36),
            ),
            onPressed: () => _launchApp(entry),
            child: Text(
              s.launchAppButton,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ),
          PopupMenuButton<String>(
            key: Key('menu_app_${entry.packageName}'),
            icon: const Icon(Icons.more_vert_rounded, color: Colors.white70),
            color: const Color(0xFF1A2942),
            onSelected: (action) async {
              switch (action) {
                case 'toggle_hide':
                  await _toggleHide(entry, !entry.isSystemHidden);
                case 'app_info':
                  await widget.services.hiddenAppsService.openAppSettings(
                    entry.packageName,
                  );
                case 'remove':
                  await _removeApp(entry);
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem<String>(
                value: 'toggle_hide',
                child: Row(
                  children: [
                    Icon(
                      entry.isSystemHidden
                          ? Icons.visibility_rounded
                          : Icons.visibility_off_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      entry.isSystemHidden
                          ? s.unhideAppAction
                          : s.hideAppAction,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'app_info',
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      s.appInfoAction,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'remove',
                child: Row(
                  children: [
                    const Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: Colors.redAccent,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      s.removeFromVaultAction,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EntryIcon extends StatelessWidget {
  const _EntryIcon({required this.iconBytes});

  final Uint8List? iconBytes;

  @override
  Widget build(BuildContext context) {
    if (iconBytes != null && iconBytes!.isNotEmpty) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.memory(
          iconBytes!,
          width: 44,
          height: 44,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        ),
      );
    }
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: AppTheme.primaryBlue.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(
        Icons.apps_rounded,
        color: Color(0xFF64B5F6),
        size: 24,
      ),
    );
  }
}

class _CopyableCommandBox extends StatelessWidget {
  const _CopyableCommandBox({
    required this.command,
    required this.copyLabel,
    required this.onCopied,
  });

  final String command;
  final String copyLabel;
  final VoidCallback onCopied;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1624),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: SelectableText(
              command,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 11.5,
                color: Color(0xFF93C5FD),
              ),
            ),
          ),
          IconButton(
            tooltip: copyLabel,
            icon: const Icon(
              Icons.copy_rounded,
              size: 18,
              color: Colors.white70,
            ),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: command));
              onCopied();
            },
          ),
        ],
      ),
    );
  }
}
