import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/app.dart';
import 'package:kurs_converter/models/hidden_app_item.dart';
import 'package:kurs_converter/screens/app_picker_screen.dart';
import 'package:kurs_converter/screens/hidden_apps_guide_screen.dart';
import 'package:kurs_converter/screens/hidden_apps_screen.dart';
import 'package:kurs_converter/screens/settings_screen.dart';
import 'package:kurs_converter/screens/vault_home_screen.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/services/hidden_apps_service.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxRounds = 80,
}) async {
  for (var i = 0; i < maxRounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 25));
    if (condition()) {
      for (var j = 0; j < 4; j++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      return;
    }
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kurs_new_features_ui_');
  });

  tearDown(() async {
    for (var attempt = 0; attempt < 5; attempt++) {
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
        break;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  group('Bilingual EN/ID switching & live exchange rates UI', () {
    testWidgets(
      'toggles ID <-> EN cleanly on ConverterScreen and refreshes live rates',
      (WidgetTester tester) async {
        final liveJson = jsonEncode(<String, Object?>{
          'result': 'success',
          'time_last_update_unix': 1766700000,
          'rates': <String, num>{
            'USD': 1,
            'IDR': 16800,
            'EUR': 0.9,
            'SGD': 1.35,
            'GBP': 0.8,
            'JPY': 150,
            'MYR': 4.4,
            'AUD': 1.55,
          },
        });

        final services = AppServices.createForTesting(
          baseDirectory: tempDir,
          exchangeRateHttpFetcher: (_) async => liveJson,
        );
        await tester.runAsync(() async {
          await services.pinService.ensureInitialized();
          await services.vaultStorageService.init();
        });

        await tester.pumpWidget(KursConverterApp(services: services));
        await tester.pumpAndSettle();

        // Starts in Indonesian with offline fallback badge.
        expect(find.text('Konversi'), findsOneWidget);
        expect(find.text('Kurs Offline'), findsOneWidget);
        expect(find.text('ID'), findsOneWidget);

        // Tap refresh button -> fetches live rates + caches to disk.
        await tester.tap(find.byKey(const Key('refresh_rates_button')));
        await _pumpUntil(
          tester,
          () => find.text('Kurs Live').evaluate().isNotEmpty,
        );
        expect(find.text('Kurs Live'), findsOneWidget);

        await tester.enterText(find.byKey(const Key('amount_input')), '1');
        await tester.tap(find.byKey(const Key('convert_button')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(find.byKey(const Key('converted_amount_text')))
              .data,
          'Rp 16.800',
        );

        // Switch language to English via top-right pill button.
        await tester.tap(find.byKey(const Key('language_toggle_button')));
        await tester.pumpAndSettle();

        expect(find.text('EN'), findsOneWidget);
        expect(find.text('Convert'), findsOneWidget);
        expect(find.text('Live Rates'), findsOneWidget);
        expect(find.text('Popular Exchange Rates'), findsOneWidget);
        expect(
          tester
              .widget<Text>(find.byKey(const Key('converted_amount_text')))
              .data,
          'Rp 16,800',
        );

        // Still zero vault/PIN hints in English mode!
        expect(find.textContaining('Vault'), findsNothing);
        expect(find.textContaining('PIN'), findsNothing);
      },
    );

    testWidgets(
      'SettingsScreen switches language to English and translates PIN errors',
      (WidgetTester tester) async {
        final services = AppServices.createForTesting(baseDirectory: tempDir);
        await tester.runAsync(() async {
          await services.pinService.ensureInitialized();
          await services.vaultStorageService.init();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: SettingsScreen(services: services),
          ),
        );
        await _pumpUntil(
          tester,
          () => find.byType(CircularProgressIndicator).evaluate().isEmpty,
        );

        expect(find.text('Pengaturan Brankas'), findsOneWidget);

        await tester.tap(find.byKey(const Key('lang_option_en')));
        await tester.pumpAndSettle();

        expect(find.text('Vault Settings'), findsOneWidget);
        expect(find.text('App Language'), findsOneWidget);
        expect(find.text('Storage Info'), findsOneWidget);
        expect(find.text('Change Secret PIN'), findsOneWidget);

        // Submit wrong current PIN -> English validation error appears.
        await tester.ensureVisible(find.byKey(const Key('old_pin_input')));
        await tester.enterText(
          find.byKey(const Key('old_pin_input')),
          '000000',
        );
        await tester.enterText(find.byKey(const Key('new_pin_input')), '2468');
        await tester.enterText(
          find.byKey(const Key('confirm_pin_input')),
          '2468',
        );
        await tester.ensureVisible(find.byKey(const Key('save_pin_button')));
        await tester.tap(find.byKey(const Key('save_pin_button')));
        await tester.pumpAndSettle();

        expect(find.text('Current PIN is incorrect.'), findsOneWidget);
      },
    );
  });

  group('VaultHomeScreen -> HiddenAppsScreen, Guide & AppPickerScreen', () {
    testWidgets(
      'opens standalone HiddenAppsGuideScreen in standard mode and adds/hides/launches banking apps in Device Owner mode',
      (WidgetTester tester) async {
        final fakeHider = FakeAppHiderPlatformAdapter(
          isDeviceOwner: false,
          installedApps: const <InstalledAppInfo>[
            InstalledAppInfo(
              packageName: 'id.co.bri.brimo',
              appName: 'BRImo',
            ),
            InstalledAppInfo(
              packageName: 'com.bca',
              appName: 'BCA mobile',
            ),
          ],
        );

        final services = AppServices.createForTesting(
          baseDirectory: tempDir,
          appHiderPlatform: fakeHider,
        );
        await tester.runAsync(() async {
          await services.pinService.ensureInitialized();
          await services.vaultStorageService.init();
          await services.fileVaultService.init();
          await services.hiddenAppsService.init();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: VaultHomeScreen(services: services),
          ),
        );
        await _pumpUntil(
          tester,
          () => find.byKey(const Key('hub_card_apps')).evaluate().isNotEmpty,
        );

        // Open Hidden Apps module from Vault Home Hub.
        await tester.ensureVisible(find.byKey(const Key('hub_card_apps')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('hub_card_apps')));
        await tester.pumpAndSettle();
        expect(find.byType(HiddenAppsScreen), findsOneWidget);

        expect(
          find.byKey(const Key('hidden_apps_capability_card')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('adb_setup_guide_button')), findsOneWidget);
        expect(
          find.byKey(const Key('oem_hide_settings_button')),
          findsOneWidget,
        );

        // Open dedicated standalone HiddenAppsGuideScreen.
        await tester.tap(find.byKey(const Key('adb_setup_guide_button')));
        await tester.pumpAndSettle();
        expect(find.byType(HiddenAppsGuideScreen), findsOneWidget);
        expect(find.text('Panduan Sembunyikan Aplikasi'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();

        // Enable Device Owner mode on fake adapter and add BRImo via FAB -> AppPickerScreen.
        fakeHider.isDeviceOwner = true;
        await tester.tap(find.byKey(const Key('hidden_apps_fab')));
        await _pumpUntil(
          tester,
          () => find
              .byKey(const Key('picker_app_id.co.bri.brimo'))
              .evaluate()
              .isNotEmpty,
        );

        expect(find.byType(AppPickerScreen), findsOneWidget);
        await tester.enterText(
          find.byKey(const Key('app_picker_search_input')),
          'BRImo',
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('picker_app_id.co.bri.brimo')),
          findsOneWidget,
        );
        expect(find.byKey(const Key('picker_app_com.bca')), findsNothing);

        await tester.tap(find.byKey(const Key('picker_app_id.co.bri.brimo')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm_add_apps_button')));
        await _pumpUntil(
          tester,
          () => find
              .byKey(const Key('hidden_app_tile_id.co.bri.brimo'))
              .evaluate()
              .isNotEmpty,
        );

        // Back in HiddenAppsScreen: BRImo is listed & hidden from Home Screen.
        expect(
          find.byKey(const Key('hidden_app_tile_id.co.bri.brimo')),
          findsOneWidget,
        );
        expect(find.text('Tersembunyi dari Home Screen'), findsOneWidget);
        expect(fakeHider.systemHiddenPackages, contains('id.co.bri.brimo'));

        // Launch BRImo from Vault -> un-hides & launches cleanly.
        await tester.tap(find.byKey(const Key('launch_app_id.co.bri.brimo')));
        await _pumpUntil(
          tester,
          () => find.text('Terlihat di Home Screen').evaluate().isNotEmpty,
        );
        expect(fakeHider.launchedPackages, contains('id.co.bri.brimo'));
        expect(find.text('Terlihat di Home Screen'), findsOneWidget);

        // Tap "Sembunyikan Semua" -> hides BRImo again.
        await tester.tap(find.byKey(const Key('rehide_all_apps_button')));
        await _pumpUntil(
          tester,
          () => find.text('Tersembunyi dari Home Screen').evaluate().isNotEmpty,
        );
        expect(fakeHider.systemHiddenPackages, contains('id.co.bri.brimo'));
        expect(find.text('Tersembunyi dari Home Screen'), findsOneWidget);
      },
    );
  });
}
