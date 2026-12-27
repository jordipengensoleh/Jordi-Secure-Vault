import 'dart:async';

import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/screens/converter_screen.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Root application widget hosting Kurs Converter, managing EN/ID localization,
/// enforcing auto-lock on backgrounding, and coordinating Hidden Apps auto re-hide.
class KursConverterApp extends StatefulWidget {
  const KursConverterApp({
    super.key,
    this.services,
    this.vaultBuilder,
  });

  final AppServices? services;
  final WidgetBuilder? vaultBuilder;

  @override
  State<KursConverterApp> createState() => _KursConverterAppState();
}

class _KursConverterAppState extends State<KursConverterApp>
    with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final AppServices _services;

  @override
  void initState() {
    super.initState();
    _services = widget.services ?? AppServices.createDefault();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _enforceAutoLock();
      unawaited(_services.hiddenAppsService.handleAppPaused());
    } else if (state == AppLifecycleState.inactive) {
      _enforceAutoLock();
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_services.hiddenAppsService.handleAppResumed());
    }
  }

  void _enforceAutoLock() {
    if (!_services.autoLockService.isUnlocked ||
        _services.autoLockService.isSuppressed) {
      return;
    }

    _services.autoLockService.markLocked();
    unawaited(_services.vaultStorageService.stopAllVideoStreams());
    unawaited(_services.fileVaultService.cleanupPreviewCache());

    _navigatorKey.currentState?.pushAndRemoveUntil<void>(
      PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => ConverterScreen(
          services: _services,
          vaultBuilder: widget.vaultBuilder,
        ),
      ),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppLocalizationsScope(
      localeService: _services.localeService,
      child: ListenableBuilder(
        listenable: _services.localeService,
        builder: (context, _) {
          return MaterialApp(
            title: 'Kurs Converter',
            debugShowCheckedModeBanner: false,
            navigatorKey: _navigatorKey,
            theme: AppTheme.lightTheme,
            locale: _services.localeService.locale,
            supportedLocales: const <Locale>[
              Locale('id'),
              Locale('en'),
            ],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: ConverterScreen(
              services: _services,
              vaultBuilder: widget.vaultBuilder,
            ),
          );
        },
      ),
    );
  }
}
