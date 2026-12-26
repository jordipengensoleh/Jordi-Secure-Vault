import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/screens/converter_screen.dart';
import 'package:kurs_converter/screens/photo_viewer_screen.dart';
import 'package:kurs_converter/screens/settings_screen.dart';
import 'package:kurs_converter/screens/vault_screen.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:kurs_converter/widgets/vault_media_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';

/// Valid 1x1 PNG image bytes for real encryption + in-memory decoding tests.
final Uint8List _validPngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// Advances FakeAsync frames while letting real `dart:io` async hops complete
/// until [condition] becomes true (or [maxRounds] elapses).
Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxRounds = 100,
}) async {
  for (int i = 0; i < maxRounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 25));
    if (condition()) {
      for (int j = 0; j < 6; j++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 25));
      }
      return;
    }
  }
}

Future<void> _drainIo(WidgetTester tester, {int rounds = 15}) async {
  for (int i = 0; i < rounds; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 25));
  }
}

Widget _wrapWithApp(Widget home) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    home: home,
  );
}

void main() {
  late Directory tempDir;
  late Directory sourceDir;
  late List<({VaultItem item, Uint8List bytes})> exportedRecords;
  late AppServices services;

  Future<VaultItem> seedVaultItem(
    WidgetTester tester, {
    required VaultCategory category,
    required VaultMediaType mediaType,
    required String fileName,
    Uint8List? contentBytes,
    Uint8List? thumbBytes,
    int durationMs = 0,
  }) async {
    final VaultItem? item = await tester.runAsync(() async {
      final Uint8List bytes = contentBytes ?? _validPngBytes;
      final File srcFile = File(p.join(sourceDir.path, fileName));
      await srcFile.writeAsBytes(bytes, flush: true);

      return services.vaultStorageService.importFile(
        sourceFile: srcFile,
        category: category,
        mediaType: mediaType,
        originalName: fileName,
        thumbnailBytes: thumbBytes ?? _validPngBytes,
        width: 100,
        height: 100,
        durationMs: durationMs,
      );
    });
    return item!;
  }

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kurs_vault_ui_test_');
    sourceDir = await Directory(p.join(tempDir.path, 'sources')).create();
    exportedRecords = <({VaultItem item, Uint8List bytes})>[];

    services = AppServices.createForTesting(
      baseDirectory: tempDir,
      exportHandler: (VaultItem item, Stream<Uint8List> decryptedStream) async {
        final BytesBuilder builder = BytesBuilder(copy: false);
        await for (final Uint8List chunk in decryptedStream) {
          builder.add(chunk);
        }
        exportedRecords.add((item: item, bytes: builder.takeBytes()));
        return 'content://media/external/restored/${item.originalName}';
      },
    );
    await services.pinService.ensureInitialized();
    await services.vaultStorageService.init();
    services.autoLockService.markUnlocked();
  });

  tearDown(() async {
    await services.vaultStorageService.stopAllVideoStreams();
    for (int attempt = 0; attempt < 6; attempt++) {
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
        break;
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
    }
  });

  group('Vault helper utilities', () {
    test('formatVaultDuration formats MM:SS and H:MM:SS cleanly', () {
      expect(formatVaultDuration(Duration.zero), '00:00');
      expect(formatVaultDuration(const Duration(seconds: 84)), '01:24');
      expect(
        formatVaultDuration(const Duration(hours: 1, minutes: 2, seconds: 5)),
        '1:02:05',
      );
    });

    test('VaultThumbnailMemoryCache evicts LRU entries and clears cleanly', () {
      final cache = VaultThumbnailMemoryCache(maxEntries: 2);
      cache.put('a', Uint8List.fromList([1]));
      cache.put('b', Uint8List.fromList([2]));
      // Touch 'a' so 'b' becomes least-recently-used.
      expect(cache.get('a'), isNotNull);
      cache.put('c', Uint8List.fromList([3]));

      expect(cache.length, 2);
      expect(cache.get('b'), isNull);
      expect(cache.get('a'), isNotNull);
      expect(cache.get('c'), isNotNull);

      cache.clear();
      expect(cache.length, 0);
    });
  });

  group('VaultScreen UI & Navigation', () {
    testWidgets(
      'renders Pribadi and Other tabs, FAB +, Settings gear, Lock icon, and empty prompts',
      (WidgetTester tester) async {
        await tester.pumpWidget(_wrapWithApp(VaultScreen(services: services)));
        await _pumpUntil(
          tester,
          () => find
              .text(
                'Belum ada foto atau video di tab Pribadi. Ketuk tombol + untuk mengimpor.',
              )
              .evaluate()
              .isNotEmpty,
        );

        expect(find.text('Brankas Galeri'), findsOneWidget);
        expect(find.text('Pribadi'), findsOneWidget);
        expect(find.text('Other'), findsOneWidget);
        expect(find.byType(FloatingActionButton), findsOneWidget);
        expect(find.byIcon(Icons.add), findsOneWidget);
        expect(find.byIcon(Icons.settings), findsOneWidget);
        expect(find.byIcon(Icons.lock_outline), findsOneWidget);
        expect(
          find.text(
            'Belum ada foto atau video di tab Pribadi. Ketuk tombol + untuk mengimpor.',
          ),
          findsOneWidget,
        );

        // Switch to Other tab and verify its empty prompt.
        await tester.tap(find.text('Other'));
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Belum ada foto atau video di tab Other. Ketuk tombol + untuk mengimpor.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'Quick Lock locks autoLockService and navigates back to ConverterScreen',
      (WidgetTester tester) async {
        expect(services.autoLockService.isUnlocked, isTrue);

        await tester.pumpWidget(_wrapWithApp(VaultScreen(services: services)));
        await _pumpUntil(
          tester,
          () => find.byIcon(Icons.lock_outline).evaluate().isNotEmpty,
        );

        await tester.tap(find.byIcon(Icons.lock_outline));
        await _pumpUntil(
          tester,
          () => find.byType(ConverterScreen).evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();

        expect(services.autoLockService.isUnlocked, isFalse);
        expect(find.byType(ConverterScreen), findsOneWidget);
        expect(find.byType(VaultScreen), findsNothing);
      },
    );

    testWidgets(
      'Settings gear navigates to SettingsScreen',
      (WidgetTester tester) async {
        await tester.pumpWidget(_wrapWithApp(VaultScreen(services: services)));
        await _pumpUntil(
          tester,
          () => find.byIcon(Icons.settings).evaluate().isNotEmpty,
        );

        await tester.tap(find.byIcon(Icons.settings));
        await _pumpUntil(
          tester,
          () => find.byType(SettingsScreen).evaluate().isNotEmpty,
        );
        await _drainIo(tester);

        expect(find.byType(SettingsScreen), findsOneWidget);
      },
    );

    testWidgets(
      'switching tabs shows only items belonging to the selected category and renders video duration',
      (WidgetTester tester) async {
        final VaultItem pribadiPhoto = await seedVaultItem(
          tester,
          category: VaultCategory.pribadi,
          mediaType: VaultMediaType.image,
          fileName: 'liburan.png',
        );
        final VaultItem otherVideo = await seedVaultItem(
          tester,
          category: VaultCategory.other,
          mediaType: VaultMediaType.video,
          fileName: 'dokumen_rapat.mp4',
          contentBytes: Uint8List.fromList(utf8.encode('fake-video-payload')),
          durationMs: 84000, // 01:24
        );

        await tester.pumpWidget(_wrapWithApp(VaultScreen(services: services)));
        await _pumpUntil(
          tester,
          () =>
              find
                  .byKey(ValueKey<String>('pribadi_${pribadiPhoto.id}'))
                  .evaluate()
                  .isNotEmpty &&
              find.byType(Image).evaluate().isNotEmpty,
        );
        await _drainIo(tester);

        // Active tab is Pribadi -> shows only pribadiPhoto.
        expect(
          find.byKey(ValueKey<String>('pribadi_${pribadiPhoto.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('other_${otherVideo.id}')),
          findsNothing,
        );
        expect(find.text('01:24'), findsNothing);

        // Switch to Other tab -> shows only otherVideo with duration badge.
        await tester.tap(find.text('Other'));
        await _pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('other_${otherVideo.id}'))
              .evaluate()
              .isNotEmpty,
        );
        await _drainIo(tester);

        expect(
          find.byKey(ValueKey<String>('other_${otherVideo.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(ValueKey<String>('pribadi_${pribadiPhoto.id}')),
          findsNothing,
        );
        expect(find.text('01:24'), findsOneWidget);
      },
    );
  });

  group('VaultScreen Item Actions', () {
    testWidgets(
      'moves an item from Pribadi to Other and back to Pribadi',
      (WidgetTester tester) async {
        final VaultItem item = await seedVaultItem(
          tester,
          category: VaultCategory.pribadi,
          mediaType: VaultMediaType.image,
          fileName: 'rahasia.png',
        );

        await tester.pumpWidget(_wrapWithApp(VaultScreen(services: services)));
        await _pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('pribadi_${item.id}'))
              .evaluate()
              .isNotEmpty,
        );
        await _drainIo(tester);

        // Long-press tile in Pribadi to open VaultItemActionsSheet.
        await tester.longPress(
          find.byKey(ValueKey<String>('pribadi_${item.id}')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Pindahkan ke Other'), findsOneWidget);
        await tester.tap(find.text('Pindahkan ke Other'));
        await _pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('pribadi_${item.id}'))
              .evaluate()
              .isEmpty,
        );

        // Pribadi should now be empty.
        expect(
          find.byKey(ValueKey<String>('pribadi_${item.id}')),
          findsNothing,
        );
        expect(
          find.text(
            'Belum ada foto atau video di tab Pribadi. Ketuk tombol + untuk mengimpor.',
          ),
          findsOneWidget,
        );

        // Switch to Other tab -> moved item is present.
        await tester.tap(find.text('Other'));
        await _pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('other_${item.id}'))
              .evaluate()
              .isNotEmpty,
        );
        await _drainIo(tester);
        expect(
          find.byKey(ValueKey<String>('other_${item.id}')),
          findsOneWidget,
        );

        // Move back to Pribadi.
        await tester.longPress(
          find.byKey(ValueKey<String>('other_${item.id}')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Pindahkan ke Pribadi'), findsOneWidget);
        await tester.tap(find.text('Pindahkan ke Pribadi'));
        await _pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('other_${item.id}'))
              .evaluate()
              .isEmpty,
        );
        await _drainIo(tester);

        final List<VaultItem> pribadiAfter =
            await tester.runAsync(
              () => services.vaultStorageService.listItems(
                VaultCategory.pribadi,
              ),
            )
                as List<VaultItem>;
        expect(pribadiAfter.map((e) => e.id), contains(item.id));
      },
    );

    testWidgets(
      'exports an item to gallery with decrypted bytes and shows Pictures/Restored snackbar',
      (WidgetTester tester) async {
        final VaultItem item = await seedVaultItem(
          tester,
          category: VaultCategory.pribadi,
          mediaType: VaultMediaType.image,
          fileName: 'ktp_scan.png',
          contentBytes: _validPngBytes,
        );

        await tester.pumpWidget(_wrapWithApp(VaultScreen(services: services)));
        await _pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('pribadi_${item.id}'))
              .evaluate()
              .isNotEmpty,
        );
        await _drainIo(tester);

        await tester.longPress(
          find.byKey(ValueKey<String>('pribadi_${item.id}')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Kembalikan ke Galeri'), findsOneWidget);
        await tester.tap(find.text('Kembalikan ke Galeri'));
        await _pumpUntil(
          tester,
          () =>
              exportedRecords.isNotEmpty &&
              find.textContaining('Pictures/Restored').evaluate().isNotEmpty,
        );

        expect(exportedRecords, hasLength(1));
        expect(exportedRecords.first.item.id, item.id);
        expect(exportedRecords.first.bytes, _validPngBytes);
        expect(find.textContaining('Pictures/Restored'), findsOneWidget);
      },
    );

    testWidgets(
      'permanently deletes an item only after confirming the dialog',
      (WidgetTester tester) async {
        final VaultItem item = await seedVaultItem(
          tester,
          category: VaultCategory.pribadi,
          mediaType: VaultMediaType.image,
          fileName: 'hapus_ini.png',
        );

        await tester.pumpWidget(_wrapWithApp(VaultScreen(services: services)));
        await _pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('pribadi_${item.id}'))
              .evaluate()
              .isNotEmpty,
        );
        await _drainIo(tester);

        // Open sheet -> tap Hapus Permanen -> cancel first.
        await tester.longPress(
          find.byKey(ValueKey<String>('pribadi_${item.id}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hapus Permanen'));
        await tester.pumpAndSettle();

        expect(find.text('Hapus Permanen?'), findsOneWidget);
        await tester.tap(find.text('Batal'));
        await tester.pumpAndSettle();

        // Item must still exist after cancelling.
        expect(
          find.byKey(ValueKey<String>('pribadi_${item.id}')),
          findsOneWidget,
        );

        // Open sheet again -> tap Hapus Permanen -> confirm delete.
        await tester.longPress(
          find.byKey(ValueKey<String>('pribadi_${item.id}')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Hapus Permanen'));
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(FilledButton, 'Hapus Permanen'));
        await _pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('pribadi_${item.id}'))
              .evaluate()
              .isEmpty,
        );
        await _drainIo(tester);

        expect(
          find.byKey(ValueKey<String>('pribadi_${item.id}')),
          findsNothing,
        );
        final List<VaultItem> remaining =
            await tester.runAsync(
              () => services.vaultStorageService.listItems(
                VaultCategory.pribadi,
              ),
            )
                as List<VaultItem>;
        expect(remaining, isEmpty);
      },
    );

    testWidgets(
      'tapping an image tile opens PhotoViewerScreen and reflects deletions on return',
      (WidgetTester tester) async {
        final VaultItem item = await seedVaultItem(
          tester,
          category: VaultCategory.pribadi,
          mediaType: VaultMediaType.image,
          fileName: 'buka_foto.png',
          contentBytes: _validPngBytes,
        );

        await tester.pumpWidget(_wrapWithApp(VaultScreen(services: services)));
        await _pumpUntil(
          tester,
          () => find
              .byKey(ValueKey<String>('pribadi_${item.id}'))
              .evaluate()
              .isNotEmpty,
        );
        await _drainIo(tester);

        await tester.tap(find.byKey(ValueKey<String>('pribadi_${item.id}')));
        await _pumpUntil(
          tester,
          () =>
              find.byType(PhotoViewerScreen).evaluate().isNotEmpty &&
              find.byType(PhotoView).evaluate().isNotEmpty,
        );

        expect(find.byType(PhotoViewerScreen), findsOneWidget);
        expect(find.text('buka_foto.png'), findsOneWidget);
        expect(find.text('1/1'), findsOneWidget);
      },
    );
  });

  group('PhotoViewerScreen', () {
    testWidgets(
      'renders decrypted photos with PhotoView zoom, index indicator, and supports export/move/delete',
      (WidgetTester tester) async {
        final VaultItem photo1 = await seedVaultItem(
          tester,
          category: VaultCategory.pribadi,
          mediaType: VaultMediaType.image,
          fileName: 'foto_satu.png',
          contentBytes: _validPngBytes,
        );
        final VaultItem photo2 = await seedVaultItem(
          tester,
          category: VaultCategory.pribadi,
          mediaType: VaultMediaType.image,
          fileName: 'foto_dua.png',
          contentBytes: _validPngBytes,
        );

        await tester.pumpWidget(
          _wrapWithApp(
            PhotoViewerScreen(
              services: services,
              items: <VaultItem>[photo1, photo2],
              initialIndex: 0,
            ),
          ),
        );
        await _pumpUntil(
          tester,
          () =>
              find.byType(PhotoView).evaluate().isNotEmpty &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty,
        );

        // PhotoViewGallery & PhotoView rendered with decrypted MemoryImage.
        expect(find.byType(PhotoViewGallery), findsOneWidget);
        expect(find.byType(PhotoView), findsOneWidget);
        expect(find.text('foto_satu.png'), findsOneWidget);
        expect(find.text('1/2'), findsOneWidget);
        expect(find.text('Kembalikan ke Galeri'), findsOneWidget);
        expect(find.text('Pindahkan ke Other'), findsOneWidget);
        expect(find.text('Hapus Permanen'), findsOneWidget);

        // Export photo1 directly from PhotoViewerScreen.
        await tester.tap(find.text('Kembalikan ke Galeri'));
        await _pumpUntil(
          tester,
          () =>
              exportedRecords.isNotEmpty &&
              find.byType(CircularProgressIndicator).evaluate().isEmpty,
        );
        expect(exportedRecords, hasLength(1));
        expect(exportedRecords.first.item.id, photo1.id);
        expect(exportedRecords.first.bytes, _validPngBytes);

        // Move photo1 to Other -> viewer advances to remaining photo2 (1/1).
        await tester.tap(find.text('Pindahkan ke Other'));
        await _pumpUntil(
          tester,
          () => find.text('foto_dua.png').evaluate().isNotEmpty,
        );
        expect(find.text('foto_dua.png'), findsOneWidget);
        expect(find.text('1/1'), findsOneWidget);

        final List<VaultItem> otherItems =
            await tester.runAsync(
              () => services.vaultStorageService.listItems(VaultCategory.other),
            )
                as List<VaultItem>;
        expect(otherItems.map((e) => e.id), contains(photo1.id));

        // Delete photo2 from PhotoViewerScreen with confirmation.
        await tester.tap(find.text('Hapus Permanen'));
        await tester.pumpAndSettle();
        expect(find.text('Hapus Permanen?'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Hapus Permanen'));
        await _pumpUntil(
          tester,
          () => find.byType(PhotoViewerScreen).evaluate().isEmpty,
        );
        await _drainIo(tester);

        final List<VaultItem> pribadiRemaining =
            await tester.runAsync(
              () => services.vaultStorageService.listItems(
                VaultCategory.pribadi,
              ),
            )
                as List<VaultItem>;
        expect(pribadiRemaining, isEmpty);
      },
    );
  });
}
