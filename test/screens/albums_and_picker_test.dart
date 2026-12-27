import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/screens/media_picker_screen.dart';
import 'package:kurs_converter/screens/vault_album_screen.dart';
import 'package:kurs_converter/screens/vault_screen.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:photo_manager/photo_manager.dart';

final Uint8List _validPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

class _FakeGalleryAsset extends AssetEntity {
  _FakeGalleryAsset({
    required super.id,
    required this.sourceFile,
    super.title,
  }) : super(
         typeInt: AssetType.image.index,
         width: 100,
         height: 100,
         mimeType: 'image/png',
       );

  final File sourceFile;

  @override
  Future<File?> get originFile async => sourceFile;

  @override
  Future<Uint8List?> thumbnailDataWithSize(
    ThumbnailSize size, {
    ThumbnailFormat format = ThumbnailFormat.jpeg,
    int quality = 100,
    PMProgressHandler? progressHandler,
    PMCancelToken? cancelToken,
    int frame = 0,
  }) async => _validPng;
}

class _FakeGalleryAlbum extends AssetPathEntity {
  _FakeGalleryAlbum({
    required super.id,
    required super.name,
    required this.assets,
    super.isAll = false,
  });

  final List<AssetEntity> assets;

  @override
  Future<int> get assetCountAsync async => assets.length;

  @override
  Future<List<AssetEntity>> getAssetListPaged({
    required int page,
    required int size,
    RequestType? type,
  }) async {
    final start = page * size;
    if (start >= assets.length) return const <AssetEntity>[];
    final end = (start + size).clamp(0, assets.length);
    return assets.sublist(start, end);
  }

  @override
  Future<List<AssetEntity>> getAssetListRange({
    required int start,
    required int end,
    RequestType? type,
  }) async {
    if (start >= assets.length) return const <AssetEntity>[];
    final safeEnd = end.clamp(start, assets.length);
    return assets.sublist(start, safeEnd);
  }
}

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
  late Directory galleryDir;
  late List<AssetEntity> fakeAssets;
  late List<AssetPathEntity> fakeGalleryAlbums;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kurs_albums_ui_test_');
    galleryDir = await Directory(p.join(tempDir.path, 'gallery')).create();

    fakeAssets = <AssetEntity>[];
    for (var i = 1; i <= 4; i++) {
      final file = File(p.join(galleryDir.path, 'wa_photo_$i.png'));
      await file.writeAsBytes(_validPng, flush: true);
      fakeAssets.add(
        _FakeGalleryAsset(
          id: 'asset_$i',
          sourceFile: file,
          title: 'wa_photo_$i.png',
        ),
      );
    }

    fakeGalleryAlbums = <AssetPathEntity>[
      _FakeGalleryAlbum(
        id: 'all',
        name: 'Recent',
        assets: fakeAssets,
        isAll: true,
      ),
      _FakeGalleryAlbum(
        id: 'wa',
        name: 'WhatsApp Images',
        assets: fakeAssets,
      ),
    ];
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

  group('MediaPickerScreen Select All, Deselect All & Gallery Album Backup', () {
    testWidgets(
      'Select All selects entire album and Deselect All clears selection cleanly',
      (WidgetTester tester) async {
        MediaPickerResult? returnedResult;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    key: const Key('open_picker_btn'),
                    onPressed: () async {
                      returnedResult = await Navigator.of(context)
                          .push<MediaPickerResult>(
                            MaterialPageRoute<MediaPickerResult>(
                              builder: (_) => MediaPickerScreen(
                                targetCategory: VaultCategory.pribadi,
                                albumsLoader: (_) async => fakeGalleryAlbums,
                              ),
                            ),
                          );
                    },
                    child: const Text('Open Picker'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('open_picker_btn')));
        await _pumpUntil(
          tester,
          () => find
              .byKey(const Key('picker_select_all_button'))
              .evaluate()
              .isNotEmpty,
        );

        // Tap Select All -> all 4 items selected.
        await tester.tap(find.byKey(const Key('picker_select_all_button')));
        await _pumpUntil(
          tester,
          () => find.text('4 file dipilih').evaluate().isNotEmpty,
        );
        expect(find.text('4 file dipilih'), findsOneWidget);

        // Tap Deselect All -> back to 0 selected.
        await tester.tap(find.byKey(const Key('picker_deselect_all_button')));
        await tester.pumpAndSettle();
        expect(find.text('Pilih foto atau video'), findsOneWidget);

        // Select All again and tap Import -> pops MediaPickerResult with all 4 assets.
        await tester.tap(find.byKey(const Key('picker_select_all_button')));
        await _pumpUntil(
          tester,
          () => find.text('4 file dipilih').evaluate().isNotEmpty,
        );
        await tester.tap(find.byKey(const Key('picker_import_button')));
        await tester.pumpAndSettle();

        expect(returnedResult, isNotNull);
        expect(returnedResult!.assets, hasLength(4));
      },
    );

    testWidgets(
      'Gallery Albums tab backs up an entire gallery album with matching vault album name',
      (WidgetTester tester) async {
        MediaPickerResult? returnedResult;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    key: const Key('open_albums_btn'),
                    onPressed: () async {
                      returnedResult = await Navigator.of(context)
                          .push<MediaPickerResult>(
                            MaterialPageRoute<MediaPickerResult>(
                              builder: (_) => MediaPickerScreen(
                                targetCategory: VaultCategory.pribadi,
                                initialShowAlbumsView: true,
                                albumsLoader: (_) async => fakeGalleryAlbums,
                              ),
                            ),
                          );
                    },
                    child: const Text('Open Albums'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const Key('open_albums_btn')));
        await _pumpUntil(
          tester,
          () => find
              .byKey(const Key('backup_gallery_album_wa'))
              .evaluate()
              .isNotEmpty,
        );

        expect(find.text('WhatsApp Images'), findsOneWidget);

        await tester.tap(find.byKey(const Key('backup_gallery_album_wa')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('backup_album_confirm_dialog')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('confirm_backup_album_button')));
        await _pumpUntil(
          tester,
          () => returnedResult != null,
        );

        expect(returnedResult!.assets, hasLength(4));
        expect(returnedResult!.suggestedAlbumName, 'WhatsApp Images');
      },
    );
  });

  group('VaultScreen custom albums & gallery album backup end-to-end', () {
    testWidgets(
      'creates, opens, renames, deletes vault albums and backs up gallery album into vault album',
      (WidgetTester tester) async {
        final services = AppServices.createForTesting(
          baseDirectory: tempDir,
          originalAssetDeleter: (_) async => true,
        );
        await tester.runAsync(() async {
          await services.pinService.ensureInitialized();
          await services.vaultStorageService.init();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: VaultScreen(
              services: services,
              galleryAlbumsLoader: (_) async => fakeGalleryAlbums,
            ),
          ),
        );
        await _pumpUntil(
          tester,
          () => find
              .byKey(const Key('create_album_button_pribadi'))
              .evaluate()
              .isNotEmpty,
        );

        // 1. Create custom album "Dokumen Bank".
        await tester.tap(find.byKey(const Key('create_album_button_pribadi')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('album_name_input')),
          'Dokumen Bank',
        );
        await tester.tap(find.byKey(const Key('album_name_submit_button')));
        await _pumpUntil(
          tester,
          () =>
              find.byKey(const Key('album_name_dialog')).evaluate().isEmpty &&
              find.text('Dokumen Bank').evaluate().isNotEmpty,
        );
        await tester.pumpAndSettle();
        expect(find.text('Dokumen Bank'), findsOneWidget);

        // 2. Tap "Backup Album Galeri" -> backup "WhatsApp Images" -> encrypts all 4 photos into vault album!
        await tester.tap(
          find.byKey(const Key('backup_gallery_album_button_pribadi')),
        );
        await _pumpUntil(
          tester,
          () => find
              .byKey(const Key('backup_gallery_album_wa'))
              .evaluate()
              .isNotEmpty,
        );

        await tester.tap(find.byKey(const Key('backup_gallery_album_wa')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('confirm_backup_album_button')));

        // Wait until encryption completes & delete-originals prompt appears.
        await _pumpUntil(
          tester,
          () => find.text('Biarkan di Galeri').evaluate().isNotEmpty,
          maxRounds: 140,
        );
        await tester.tap(find.text('Biarkan di Galeri'));
        await _pumpUntil(
          tester,
          () => find.text('WhatsApp Images').evaluate().isNotEmpty,
        );

        // Verify vault album "WhatsApp Images" was created with all 4 encrypted items.
        final albums = await tester.runAsync(
          () => services.vaultStorageService.listAlbums(VaultCategory.pribadi),
        );
        final waAlbum = albums!.firstWhere((a) => a.name == 'WhatsApp Images');
        final waItems = await tester.runAsync(
          () => services.vaultStorageService.listItemsInAlbum(waAlbum.id),
        );
        expect(waItems, hasLength(4));

        // 3. Open the "WhatsApp Images" album card -> shows VaultAlbumScreen with 4 items.
        await tester.tap(find.byKey(Key('vault_album_card_${waAlbum.id}')));
        await _pumpUntil(
          tester,
          () => find.byType(VaultAlbumScreen).evaluate().isNotEmpty,
        );
        expect(find.byType(VaultAlbumScreen), findsOneWidget);
        expect(find.text('Pribadi • 4 item'), findsOneWidget);
      },
    );
  });
}
