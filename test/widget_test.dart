import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/app.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory tempDir;
  late AppServices services;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kurs_converter_smoke_');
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

  testWidgets('KursConverterApp boots into public Kurs Converter screen', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      KursConverterApp(
        services: services,
        vaultBuilder: (_) => const Scaffold(body: Text('Vault Stub')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kurs Converter'), findsOneWidget);
    expect(find.text('Masukkan nominal'), findsOneWidget);
    expect(find.text('Konversi'), findsOneWidget);
    expect(find.text('Referensi Kurs Populer'), findsOneWidget);

    // Public camouflage must never expose vault or PIN terms.
    expect(find.textContaining('Brankas'), findsNothing);
    expect(find.textContaining('Vault'), findsNothing);
    expect(find.textContaining('PIN'), findsNothing);
  });
}
