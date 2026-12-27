import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/app.dart';
import 'package:kurs_converter/models/vault_file_item.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/screens/document_viewer_screen.dart';
import 'package:kurs_converter/screens/documents_vault_screen.dart';
import 'package:kurs_converter/screens/folders_vault_screen.dart';
import 'package:kurs_converter/screens/vault_folder_detail_screen.dart';
import 'package:kurs_converter/screens/vault_home_screen.dart';
import 'package:kurs_converter/screens/vault_screen.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/services/file_vault_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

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
  late Directory extDir;
  late FakeFileVaultPlatformAdapter fakeFilePlatform;
  late AppServices services;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kurs_v2_hub_test_');
    extDir = await Directory(p.join(tempDir.path, 'external')).create();

    final pdfFile = File(p.join(extDir.path, 'invoice.pdf'));
    final docFile = File(p.join(extDir.path, 'contract.docx'));
    final xlsFile = File(p.join(extDir.path, 'budget.xlsx'));
    final txtFile = File(p.join(extDir.path, 'catatan.txt'));

    await pdfFile.writeAsBytes(utf8.encode('%PDF-1.4 fake pdf'), flush: true);
    await docFile.writeAsBytes(utf8.encode('PK fake docx payload long'), flush: true);
    await xlsFile.writeAsBytes(utf8.encode('PK fake xlsx'), flush: true);
    await txtFile.writeAsBytes(utf8.encode('Catatan rahasia 2026'), flush: true);

    fakeFilePlatform = FakeFileVaultPlatformAdapter(
      nextPickedDocuments: <PickedExternalFile>[
        PickedExternalFile(
          uri: 'content://doc/pdf',
          displayName: 'invoice.pdf',
          mimeType: 'application/pdf',
          sizeBytes: await pdfFile.length(),
          tempPath: pdfFile.path,
        ),
        PickedExternalFile(
          uri: 'content://doc/docx',
          displayName: 'contract.docx',
          mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          sizeBytes: await docFile.length(),
          tempPath: docFile.path,
        ),
        PickedExternalFile(
          uri: 'content://doc/xlsx',
          displayName: 'budget.xlsx',
          mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
          sizeBytes: await xlsFile.length(),
          tempPath: xlsFile.path,
        ),
        PickedExternalFile(
          uri: 'content://doc/txt',
          displayName: 'catatan.txt',
          mimeType: 'text/plain',
          sizeBytes: await txtFile.length(),
          tempPath: txtFile.path,
        ),
      ],
      nextPickedFolder: PickedExternalFolder(
        folderName: 'Berkas Pajak',
        treeUri: 'content://tree/pajak',
        files: <PickedExternalFile>[
          PickedExternalFile(
            uri: 'content://tree/pajak/invoice.pdf',
            displayName: 'invoice.pdf',
            relativePath: '2026/invoice.pdf',
            mimeType: 'application/pdf',
            sizeBytes: await pdfFile.length(),
            tempPath: pdfFile.path,
          ),
          PickedExternalFile(
            uri: 'content://tree/pajak/budget.xlsx',
            displayName: 'budget.xlsx',
            relativePath: '2026/budget.xlsx',
            mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            sizeBytes: await xlsFile.length(),
            tempPath: xlsFile.path,
          ),
        ],
      ),
    );

    services = AppServices.createForTesting(
      baseDirectory: tempDir,
      fileVaultPlatform: fakeFilePlatform,
    );
    await services.pinService.ensureInitialized();
    await services.vaultStorageService.init();
    await services.fileVaultService.init();
    await services.hiddenAppsService.init();
  });

  tearDown(() async {
    await services.vaultStorageService.stopAllVideoStreams();
    for (var i = 0; i < 5; i++) {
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

  testWidgets(
    'PIN unlock opens Samsung Secure Folder-style VaultHomeScreen with Gallery (All Media + Filter/Sort), Documents (PDF/DOC/XLS filter + viewer), and Folders (Hide Device Folder)',
    (WidgetTester tester) async {
      // Seed 1 photo in Pribadi and 1 video in Other so All Media tab & filter are tested.
      await tester.runAsync(() async {
        final photo = File(p.join(extDir.path, 'sample.jpg'));
        final video = File(p.join(extDir.path, 'clip.mp4'));
        await photo.writeAsBytes(List<int>.filled(300, 1), flush: true);
        await video.writeAsBytes(List<int>.filled(900, 2), flush: true);
        await services.vaultStorageService.importFile(
          sourceFile: photo,
          category: VaultCategory.pribadi,
          mediaType: VaultMediaType.image,
          originalName: 'sample.jpg',
        );
        await services.vaultStorageService.importFile(
          sourceFile: video,
          category: VaultCategory.other,
          mediaType: VaultMediaType.video,
          originalName: 'clip.mp4',
        );
      });

      await tester.pumpWidget(KursConverterApp(services: services));
      await tester.pumpAndSettle();

      // 1. Enter secret PIN 123456 -> lands on VaultHomeScreen (NOT directly Gallery!).
      await tester.enterText(find.byKey(const Key('amount_input')), '123456');
      await tester.tap(find.byKey(const Key('convert_button')));
      await _pumpUntil(
        tester,
        () => find.byType(VaultHomeScreen).evaluate().isNotEmpty,
      );

      expect(find.byType(VaultHomeScreen), findsOneWidget);
      expect(find.byKey(const Key('hub_card_gallery')), findsOneWidget);
      expect(find.byKey(const Key('hub_card_documents')), findsOneWidget);
      expect(find.byKey(const Key('hub_card_folders')), findsOneWidget);
      expect(find.byKey(const Key('hub_card_apps')), findsOneWidget);

      // 2. Open Gallery -> verify All Media tab shows both items + Photos filter shows only photo.
      await tester.ensureVisible(find.byKey(const Key('hub_card_gallery')));
      await tester.tap(find.byKey(const Key('hub_card_gallery')));
      await _pumpUntil(
        tester,
        () =>
            find.byType(CircularProgressIndicator).evaluate().isEmpty &&
            find.byKey(const Key('all_media_tab')).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(find.byType(VaultScreen), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('all_media_tab')),
          matching: find.byType(Text),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('sample.jpg'), findsOneWidget);
      expect(find.text('clip.mp4'), findsOneWidget);

      await tester.tap(find.byKey(const Key('gallery_filter_photos')));
      await tester.pumpAndSettle();
      expect(find.text('sample.jpg'), findsOneWidget);
      expect(find.text('clip.mp4'), findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byType(VaultScreen),
          matching: find.byType(BackButton),
        ),
      );
      await tester.pumpAndSettle();

      // 3. Open Documents Vault -> import 4 documents -> test PDF, DOC, XLS filters & text viewer!
      await tester.ensureVisible(find.byKey(const Key('hub_card_documents')));
      await tester.tap(find.byKey(const Key('hub_card_documents')));
      await _pumpUntil(
        tester,
        () =>
            find.byType(CircularProgressIndicator).evaluate().isEmpty &&
            find.byKey(const Key('documents_fab')).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(find.byType(DocumentsVaultScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('documents_fab')));
      await _pumpUntil(
        tester,
        () => find.text('Simpan Asli').evaluate().isNotEmpty,
      );
      await tester.tap(find.text('Simpan Asli'));
      await _pumpUntil(
        tester,
        () => find.text('invoice.pdf').evaluate().isNotEmpty,
      );

      expect(find.text('invoice.pdf'), findsOneWidget);
      expect(find.text('contract.docx'), findsOneWidget);
      expect(find.text('budget.xlsx'), findsOneWidget);
      expect(find.text('catatan.txt'), findsOneWidget);

      // Filter PDF only
      await tester.tap(find.byKey(const Key('doc_filter_pdf')));
      await tester.pumpAndSettle();
      expect(find.text('invoice.pdf'), findsOneWidget);
      expect(find.text('contract.docx'), findsNothing);

      // Filter XLS only
      await tester.tap(find.byKey(const Key('doc_filter_xls')));
      await tester.pumpAndSettle();
      expect(find.text('budget.xlsx'), findsOneWidget);
      expect(find.text('invoice.pdf'), findsNothing);

      // Back to All -> open catatan.txt in built-in decrypted viewer
      await tester.tap(find.byKey(const Key('doc_filter_all')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('catatan.txt'));
      await _pumpUntil(
        tester,
        () => find.byKey(const Key('doc_viewer_text_content')).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(find.byType(DocumentViewerScreen), findsOneWidget);
      expect(find.text('Catatan rahasia 2026'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(DocumentViewerScreen),
          matching: find.byType(BackButton),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(DocumentsVaultScreen),
          matching: find.byType(BackButton),
        ),
      );
      await tester.pumpAndSettle();

      // 4. Open Folders Vault -> Hide Device Folder "Berkas Pajak" -> confirm remove original -> browse & filter!
      await tester.ensureVisible(find.byKey(const Key('hub_card_folders')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('hub_card_folders')));
      await _pumpUntil(
        tester,
        () =>
            find.byType(CircularProgressIndicator).evaluate().isEmpty &&
            find.byKey(const Key('folders_fab')).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(find.byType(FoldersVaultScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('folders_fab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fab_hide_device_folder')));
      await _pumpUntil(
        tester,
        () => find
            .byKey(const Key('confirm_delete_original_folder_button'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.tap(
        find.byKey(const Key('confirm_delete_original_folder_button')),
      );
      await _pumpUntil(
        tester,
        () => find.text('Berkas Pajak').evaluate().isNotEmpty,
      );

      expect(fakeFilePlatform.deletedUris, contains('content://tree/pajak'));
      expect(find.text('Berkas Pajak'), findsOneWidget);

      // Open folder detail and filter PDF inside folder
      await tester.tap(find.text('Berkas Pajak'));
      await _pumpUntil(
        tester,
        () => find.byType(VaultFolderDetailScreen).evaluate().isNotEmpty,
      );
      expect(find.text('invoice.pdf'), findsOneWidget);
      expect(find.text('budget.xlsx'), findsOneWidget);

      await tester.tap(find.byKey(const Key('folder_filter_pdf')));
      await tester.pumpAndSettle();
      expect(find.text('invoice.pdf'), findsOneWidget);
      expect(find.text('budget.xlsx'), findsNothing);
    },
  );
}
