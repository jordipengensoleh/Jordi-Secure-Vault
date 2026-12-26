import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/app.dart';
import 'package:kurs_converter/models/currency_models.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/screens/converter_screen.dart';
import 'package:kurs_converter/screens/settings_screen.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

class _TestVaultDestination extends StatelessWidget {
  const _TestVaultDestination();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Brankas Test')),
      body: Center(
        child: Text(
          Navigator.of(context).canPop() ? 'CAN_POP' : 'ROOT_VAULT',
          key: const Key('vault_route_status'),
        ),
      ),
    );
  }
}

void main() {
  late Directory tempDir;
  late AppServices services;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kurs_converter_ui_test_');
    services = AppServices.createForTesting(baseDirectory: tempDir);
    await services.pinService.ensureInitialized();
    await services.vaultStorageService.init();
  });

  tearDown(() async {
    await services.vaultStorageService.stopAllVideoStreams();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<File> createSampleFile(String name, int sizeBytes) async {
    final file = File(p.join(tempDir.path, name));
    final bytes = List<int>.generate(sizeBytes, (i) => i % 251);
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  Future<void> pumpUntilLoaded(WidgetTester tester) async {
    for (var i = 0; i < 50; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) {
        break;
      }
    }
    await tester.pumpAndSettle();
  }

  String textByKey(WidgetTester tester, String key) {
    return tester.widget<Text>(find.byKey(Key(key))).data ?? '';
  }

  group('ConverterScreen decoy behavior & secret door trigger', () {
    testWidgets(
      'converts USD to IDR for 1 and 10, handles swap and non-PIN numbers cleanly',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          KursConverterApp(
            services: services,
            vaultBuilder: (_) => const _TestVaultDestination(),
          ),
        );
        await tester.pumpAndSettle();

        // Default 1 USD -> Rp 16.000
        await tester.enterText(find.byKey(const Key('amount_input')), '1');
        await tester.pump();
        expect(find.byKey(const Key('clear_amount_button')), findsOneWidget);

        await tester.tap(find.byKey(const Key('convert_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('conversion_result_card')), findsOneWidget);
        expect(textByKey(tester, 'converted_amount_text'), 'Rp 16.000');
        expect(textByKey(tester, 'unit_rate_text'), '1 USD = Rp 16.000');

        // 10 USD -> Rp 160.000
        await tester.enterText(find.byKey(const Key('amount_input')), '10');
        await tester.tap(find.byKey(const Key('convert_button')));
        await tester.pumpAndSettle();

        expect(textByKey(tester, 'converted_amount_text'), 'Rp 160.000');

        // Swap currencies: USD->IDR becomes IDR->USD
        await tester.tap(find.byKey(const Key('swap_currencies_button')));
        await tester.pumpAndSettle();

        await tester.enterText(find.byKey(const Key('amount_input')), '16000');
        await tester.tap(find.byKey(const Key('convert_button')));
        await tester.pumpAndSettle();

        expect(
          textByKey(tester, 'converted_amount_text'),
          CurrencyConverterEngine.formatAmount(1, 'USD'),
        );

        // Non-PIN 6-digit number converts normally with zero error and stays locked.
        await tester.tap(find.byKey(const Key('swap_currencies_button')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const Key('amount_input')), '654321');
        await tester.tap(find.byKey(const Key('convert_button')));
        await tester.pumpAndSettle();

        expect(services.autoLockService.isUnlocked, isFalse);
        expect(find.byType(ConverterScreen), findsOneWidget);
        expect(find.byType(_TestVaultDestination), findsNothing);
        expect(find.textContaining('PIN'), findsNothing);
        expect(find.textContaining('salah'), findsNothing);
        expect(
          textByKey(tester, 'converted_amount_text'),
          CurrencyConverterEngine.formatAmount(654321 * 16000, 'IDR'),
        );

        // Clear button clears input and empty input converts 0 cleanly.
        await tester.tap(find.byKey(const Key('clear_amount_button')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('convert_button')));
        await tester.pumpAndSettle();
        expect(textByKey(tester, 'converted_amount_text'), 'Rp 0');
      },
    );

    testWidgets(
      'entering secret PIN 123456 + Konversi replaces route with Vault and clears input',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          KursConverterApp(
            services: services,
            vaultBuilder: (_) => const _TestVaultDestination(),
          ),
        );
        await tester.pumpAndSettle();

        final amountField = find.byKey(const Key('amount_input'));
        final controller = tester.widget<TextField>(amountField).controller!;

        await tester.enterText(amountField, '123456');
        await tester.pump();
        expect(controller.text, '123456');

        await tester.tap(find.byKey(const Key('convert_button')));
        await tester.pumpAndSettle();

        // Input was cleared immediately before/during transition.
        expect(controller.text, isEmpty);
        expect(services.autoLockService.isUnlocked, isTrue);

        // Replaced route (pushReplacement -> cannot pop back to converter).
        expect(find.byType(_TestVaultDestination), findsOneWidget);
        expect(find.byType(ConverterScreen), findsNothing);
        expect(find.text('ROOT_VAULT'), findsOneWidget);
      },
    );
  });

  group('KursConverterApp auto-lock lifecycle protection', () {
    Future<void> unlockVault(WidgetTester tester) async {
      await tester.enterText(find.byKey(const Key('amount_input')), '123456');
      await tester.tap(find.byKey(const Key('convert_button')));
      await tester.pumpAndSettle();
      expect(find.byType(_TestVaultDestination), findsOneWidget);
      expect(services.autoLockService.isUnlocked, isTrue);
    }

    testWidgets(
      'locks immediately on AppLifecycleState.paused and AppLifecycleState.inactive',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          KursConverterApp(
            services: services,
            vaultBuilder: (_) => const _TestVaultDestination(),
          ),
        );
        await tester.pumpAndSettle();

        // Case 1: paused (Flutter suspends frames while paused, then renders ConverterScreen immediately on resume)
        await unlockVault(tester);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        expect(services.autoLockService.isUnlocked, isFalse);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        expect(find.byType(ConverterScreen), findsOneWidget);
        expect(find.byType(_TestVaultDestination), findsNothing);

        // Case 2: inactive (frames remain enabled, immediately swaps to ConverterScreen)
        await unlockVault(tester);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        await tester.pumpAndSettle();

        expect(services.autoLockService.isUnlocked, isFalse);
        expect(find.byType(ConverterScreen), findsOneWidget);
        expect(find.byType(_TestVaultDestination), findsNothing);
      },
    );

    testWidgets(
      'does NOT auto-lock while autoLockService.isSuppressed is true',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          KursConverterApp(
            services: services,
            vaultBuilder: (_) => const _TestVaultDestination(),
          ),
        );
        await tester.pumpAndSettle();

        await unlockVault(tester);

        final completer = Completer<void>();
        final suppressedFuture = services.autoLockService
            .runWithAutoLockSuppressed(() => completer.future);
        expect(services.autoLockService.isSuppressed, isTrue);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        // Still unlocked and still on vault screen!
        expect(services.autoLockService.isUnlocked, isTrue);
        expect(find.byType(_TestVaultDestination), findsOneWidget);
        expect(find.byType(ConverterScreen), findsNothing);

        completer.complete();
        await suppressedFuture;
        expect(services.autoLockService.isSuppressed, isFalse);

        // Once suppression ends, pausing locks back to Kurs Converter.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        expect(services.autoLockService.isUnlocked, isFalse);

        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await tester.pumpAndSettle();

        expect(find.byType(ConverterScreen), findsOneWidget);
        expect(find.byType(_TestVaultDestination), findsNothing);
      },
    );
  });

  group('SettingsScreen storage stats and PIN change validation', () {
    Widget buildSettingsApp() {
      return MaterialApp(
        theme: AppTheme.lightTheme,
        home: SettingsScreen(services: services),
      );
    }

    Future<void> submitPinChange(
      WidgetTester tester, {
      required String oldPin,
      required String newPin,
      required String confirmPin,
    }) async {
      final oldField = find.byKey(const Key('old_pin_input'));
      final newField = find.byKey(const Key('new_pin_input'));
      final confirmField = find.byKey(const Key('confirm_pin_input'));
      final saveButton = find.byKey(const Key('save_pin_button'));

      await tester.ensureVisible(oldField);
      await tester.enterText(oldField, oldPin);
      await tester.ensureVisible(newField);
      await tester.enterText(newField, newPin);
      await tester.ensureVisible(confirmField);
      await tester.enterText(confirmField, confirmPin);
      await tester.ensureVisible(saveButton);
      await tester.tap(saveButton);
      await tester.pumpAndSettle();
    }

    testWidgets(
      'displays accurate storage stats and refreshes when vault changes',
      (WidgetTester tester) async {
        final expectedStats = await tester.runAsync(() async {
          final photo1 = await createSampleFile('photo1.jpg', 2048);
          final photo2 = await createSampleFile('photo2.jpg', 3072);
          final video1 = await createSampleFile('video1.mp4', 8192);

          await services.vaultStorageService.importFile(
            sourceFile: photo1,
            category: VaultCategory.pribadi,
            mediaType: VaultMediaType.image,
          );
          await services.vaultStorageService.importFile(
            sourceFile: photo2,
            category: VaultCategory.pribadi,
            mediaType: VaultMediaType.image,
          );
          await services.vaultStorageService.importFile(
            sourceFile: video1,
            category: VaultCategory.other,
            mediaType: VaultMediaType.video,
          );
          return services.vaultStorageService.getStorageStats();
        });

        await tester.pumpWidget(buildSettingsApp());
        await pumpUntilLoaded(tester);

        expect(find.text('Pengaturan Brankas'), findsOneWidget);
        expect(find.text('Info Penyimpanan'), findsOneWidget);
        expect(
          textByKey(tester, 'total_storage_size_text'),
          VaultStorageStats.formatBytes(expectedStats!.totalBytes),
        );
        expect(textByKey(tester, 'total_items_count_text'), '3');
        expect(find.byKey(const Key('storage_breakdown_bar')), findsOneWidget);
        expect(find.text('Pribadi (2 file)'), findsOneWidget);
        expect(find.text('Other (1 file)'), findsOneWidget);
        expect(find.text('Foto'), findsOneWidget);
        expect(find.text('Video'), findsOneWidget);

        // Import an additional file and tap refresh.
        final updatedStats = await tester.runAsync(() async {
          final photo3 = await createSampleFile('photo3.jpg', 4096);
          await services.vaultStorageService.importFile(
            sourceFile: photo3,
            category: VaultCategory.other,
            mediaType: VaultMediaType.image,
          );
          return services.vaultStorageService.getStorageStats();
        });

        await tester.tap(find.byKey(const Key('refresh_storage_button')));
        await pumpUntilLoaded(tester);

        expect(textByKey(tester, 'total_items_count_text'), '4');
        expect(
          textByKey(tester, 'total_storage_size_text'),
          VaultStorageStats.formatBytes(updatedStats!.totalBytes),
        );
        expect(find.text('Other (2 file)'), findsOneWidget);
      },
    );

    testWidgets(
      'enforces PIN change validation and updates PIN on valid submission',
      (WidgetTester tester) async {
        await tester.pumpWidget(buildSettingsApp());
        await pumpUntilLoaded(tester);

        // 1. Wrong old PIN
        await submitPinChange(
          tester,
          oldPin: '999999',
          newPin: '2468',
          confirmPin: '2468',
        );
        expect(find.byKey(const Key('pin_error_banner')), findsOneWidget);
        expect(find.textContaining('PIN lama tidak sesuai'), findsOneWidget);

        // 2. New PIN shorter than 4 digits
        await submitPinChange(
          tester,
          oldPin: '123456',
          newPin: '123',
          confirmPin: '123',
        );
        expect(find.byKey(const Key('pin_error_banner')), findsOneWidget);
        expect(find.textContaining('4 hingga 8 digit'), findsOneWidget);

        // 3. New PIN longer than 8 digits
        await submitPinChange(
          tester,
          oldPin: '123456',
          newPin: '123456789',
          confirmPin: '123456789',
        );
        expect(find.byKey(const Key('pin_error_banner')), findsOneWidget);
        expect(find.textContaining('4 hingga 8 digit'), findsOneWidget);

        // 4. Non-numeric new PIN
        await submitPinChange(
          tester,
          oldPin: '123456',
          newPin: '12ab',
          confirmPin: '12ab',
        );
        expect(find.byKey(const Key('pin_error_banner')), findsOneWidget);
        expect(find.textContaining('hanya boleh berisi angka'), findsOneWidget);

        // 5. Confirmation mismatch
        await submitPinChange(
          tester,
          oldPin: '123456',
          newPin: '246810',
          confirmPin: '246811',
        );
        expect(find.byKey(const Key('pin_error_banner')), findsOneWidget);
        expect(find.textContaining('tidak cocok'), findsOneWidget);

        // 6. Valid PIN change
        await submitPinChange(
          tester,
          oldPin: '123456',
          newPin: '246810',
          confirmPin: '246810',
        );
        expect(find.byKey(const Key('pin_error_banner')), findsNothing);
        expect(find.byKey(const Key('pin_success_banner')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('pin_success_banner')),
            matching: find.text('PIN rahasia berhasil diperbarui.'),
          ),
          findsOneWidget,
        );

        // Inputs cleared after success.
        final oldField = tester.widget<TextField>(
          find.byKey(const Key('old_pin_input')),
        );
        final newField = tester.widget<TextField>(
          find.byKey(const Key('new_pin_input')),
        );
        final confirmField = tester.widget<TextField>(
          find.byKey(const Key('confirm_pin_input')),
        );
        expect(oldField.controller!.text, isEmpty);
        expect(newField.controller!.text, isEmpty);
        expect(confirmField.controller!.text, isEmpty);

        // Persisted PIN updated.
        expect(await services.pinService.verifyPin('123456'), isFalse);
        expect(await services.pinService.verifyPin('246810'), isTrue);
      },
    );
  });
}
