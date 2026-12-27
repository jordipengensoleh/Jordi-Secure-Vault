import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/models/vault_file_item.dart';
import 'package:kurs_converter/models/vault_filter_sort.dart';
import 'package:kurs_converter/models/vault_item.dart';
import 'package:kurs_converter/services/crypto_service.dart';
import 'package:kurs_converter/services/file_vault_service.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late Directory srcDir;
  late Uint8List fixedKey;
  late CryptoService crypto;
  late FakeFileVaultPlatformAdapter fakePlatform;
  late FileVaultService service;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kurs_file_vault_test_');
    srcDir = await Directory(p.join(tempDir.path, 'src')).create();
    fixedKey = Uint8List.fromList(List<int>.generate(32, (i) => (i * 11 + 5) & 0xFF));
    crypto = CryptoService.withKey(fixedKey);
    fakePlatform = FakeFileVaultPlatformAdapter();
    service = FileVaultService(
      cryptoService: crypto,
      baseDirectory: tempDir,
      platform: fakePlatform,
    );
    await service.init();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('FileVaultService encryption, folders, duplicates & export', () {
    test('encrypts documents and folders on disk with zero plaintext leaks and survives reload', () async {
      final pdfBytes = Uint8List.fromList(utf8.encode('%PDF-1.7 SECRET_BANK_STATEMENT'));
      final xlsxBytes = Uint8List.fromList(utf8.encode('PK_SECRET_BUDGET_SHEET_2026'));

      final pdfSrc = File(p.join(srcDir.path, 'rekening_koran.pdf'));
      final xlsxSrc = File(p.join(srcDir.path, 'keuangan_2026.xlsx'));
      await pdfSrc.writeAsBytes(pdfBytes, flush: true);
      await xlsxSrc.writeAsBytes(xlsxBytes, flush: true);

      final docItem = await service.importLocalFile(
        sourceFile: pdfSrc,
        originalName: 'rekening_koran.pdf',
        sourceUri: 'content://docs/1',
      );
      expect(docItem.fileKind, VaultFileKind.pdf);

      final folder = await service.createFolder(name: 'Pajak Rahasia');
      final folderFile = await service.importLocalFile(
        sourceFile: xlsxSrc,
        originalName: 'keuangan_2026.xlsx',
        folderId: folder.id,
        relativePath: '2026/keuangan_2026.xlsx',
      );
      expect(folderFile.fileKind, VaultFileKind.xls);

      // Verify index & encrypted payloads have ZERO plaintext leaks.
      final rawIndex = await File(p.join(tempDir.path, 'vault', 'files_index.dat')).readAsBytes();
      final indexText = utf8.decode(rawIndex, allowMalformed: true);
      expect(indexText, isNot(contains('rekening_koran.pdf')));
      expect(indexText, isNot(contains('Pajak Rahasia')));

      final rawDoc = await File(
        p.join(tempDir.path, 'vault', 'documents', docItem.encryptedFileName),
      ).readAsBytes();
      expect(utf8.decode(rawDoc, allowMalformed: true), isNot(contains('SECRET_BANK_STATEMENT')));

      // Reload into fresh service instance.
      final reloaded = FileVaultService(
        cryptoService: CryptoService.withKey(fixedKey),
        baseDirectory: tempDir,
        platform: fakePlatform,
      );
      await reloaded.init();
      expect((await reloaded.listDocuments()).single, docItem);
      expect((await reloaded.listFolders()).single, folder);
      expect((await reloaded.listFilesInFolder(folder.id)).single, folderFile);
      expect(await reloaded.readFileBytes(docItem), pdfBytes);
      expect(await reloaded.readFileBytes(folderFile), xlsxBytes);

      // Duplicate detection catches existing document by URI & by name+size.
      final dupScan = await reloaded.detectDuplicateFiles(<PickedExternalFile>[
        PickedExternalFile(
          uri: 'content://docs/1',
          displayName: 'rekening_koran.pdf',
          mimeType: 'application/pdf',
          sizeBytes: pdfBytes.length,
        ),
        const PickedExternalFile(
          uri: 'content://docs/2',
          displayName: 'kontrak_baru.docx',
          mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
          sizeBytes: 999,
        ),
      ]);
      expect(dupScan.duplicateFiles, hasLength(1));
      expect(dupScan.uniqueFiles, hasLength(1));

      // Export streams exact decrypted bytes.
      final dest = await reloaded.exportFileToDevice(docItem);
      expect(dest, contains('rekening_koran.pdf'));
      expect(fakePlatform.exportedFiles.single.bytes, pdfBytes);

      // Delete folder removes all encrypted folder files permanently.
      await reloaded.deleteFolder(folder.id);
      expect(await reloaded.listFolders(), isEmpty);
      expect(await reloaded.listFilesInFolder(folder.id), isEmpty);
      expect(
        await File(p.join(tempDir.path, 'vault', 'folders', folderFile.encryptedFileName)).exists(),
        isFalse,
      );
    });
  });

  group('VaultFilterSortEngine universal filtering & sorting', () {
    test('filters documents by PDF/DOC/XLS/PPT/Other and sorts by date, size, type, and name', () {
      final t1 = DateTime.utc(2026, 1, 1);
      final t2 = DateTime.utc(2026, 6, 1);
      final t3 = DateTime.utc(2026, 12, 1);

      final items = <VaultFileItem>[
        VaultFileItem(
          id: '1',
          originalName: 'zeta_report.pdf',
          mimeType: 'application/pdf',
          encryptedFileName: '1.dat',
          ivBase64: 'iv',
          fileKind: VaultFileKind.pdf,
          originalSizeBytes: 500,
          importedAt: t2,
        ),
        VaultFileItem(
          id: '2',
          originalName: 'alpha_contract.docx',
          mimeType: 'application/msword',
          encryptedFileName: '2.dat',
          ivBase64: 'iv',
          fileKind: VaultFileKind.doc,
          originalSizeBytes: 5000,
          importedAt: t1,
        ),
        VaultFileItem(
          id: '3',
          originalName: 'budget.xlsx',
          mimeType: 'application/vnd.ms-excel',
          encryptedFileName: '3.dat',
          ivBase64: 'iv',
          fileKind: VaultFileKind.xls,
          originalSizeBytes: 2000,
          importedAt: t3,
        ),
      ];

      expect(
        VaultFilterSortEngine.applyDocumentFilterAndSort(
          items,
          filter: DocumentTypeFilter.pdf,
          sortOrder: VaultSortOrder.dateNewest,
        ).map((e) => e.id),
        <String>['1'],
      );
      expect(
        VaultFilterSortEngine.applyDocumentFilterAndSort(
          items,
          filter: DocumentTypeFilter.doc,
          sortOrder: VaultSortOrder.dateNewest,
        ).map((e) => e.id),
        <String>['2'],
      );
      expect(
        VaultFilterSortEngine.applyDocumentFilterAndSort(
          items,
          filter: DocumentTypeFilter.xls,
          sortOrder: VaultSortOrder.dateNewest,
        ).map((e) => e.id),
        <String>['3'],
      );

      // Sort newest -> 3, 1, 2
      expect(
        VaultFilterSortEngine.applyDocumentFilterAndSort(
          items,
          filter: DocumentTypeFilter.all,
          sortOrder: VaultSortOrder.dateNewest,
        ).map((e) => e.id),
        <String>['3', '1', '2'],
      );
      // Sort oldest -> 2, 1, 3
      expect(
        VaultFilterSortEngine.applyDocumentFilterAndSort(
          items,
          filter: DocumentTypeFilter.all,
          sortOrder: VaultSortOrder.dateOldest,
        ).map((e) => e.id),
        <String>['2', '1', '3'],
      );
      // Sort size largest -> 2 (5000), 3 (2000), 1 (500)
      expect(
        VaultFilterSortEngine.applyDocumentFilterAndSort(
          items,
          filter: DocumentTypeFilter.all,
          sortOrder: VaultSortOrder.sizeLargest,
        ).map((e) => e.id),
        <String>['2', '3', '1'],
      );
      // Sort file type -> pdf (1), doc (2), xls (3)
      expect(
        VaultFilterSortEngine.applyDocumentFilterAndSort(
          items,
          filter: DocumentTypeFilter.all,
          sortOrder: VaultSortOrder.fileType,
        ).map((e) => e.id),
        <String>['1', '2', '3'],
      );
    });

    test('filters and sorts gallery media items cleanly', () {
      final items = <VaultItem>[
        VaultItem(
          id: 'p1',
          originalName: 'photo.jpg',
          mimeType: 'image/jpeg',
          encryptedFileName: 'p1.dat',
          ivBase64: 'iv',
          mediaType: VaultMediaType.image,
          category: VaultCategory.pribadi,
          originalSizeBytes: 1000,
          importedAt: DateTime.utc(2026, 1, 1),
        ),
        VaultItem(
          id: 'v1',
          originalName: 'clip.mp4',
          mimeType: 'video/mp4',
          encryptedFileName: 'v1.dat',
          ivBase64: 'iv',
          mediaType: VaultMediaType.video,
          category: VaultCategory.other,
          originalSizeBytes: 9000,
          importedAt: DateTime.utc(2026, 2, 1),
        ),
      ];

      expect(
        VaultFilterSortEngine.applyGalleryFilterAndSort(
          items,
          filter: GalleryMediaFilter.photos,
          sortOrder: VaultSortOrder.dateNewest,
        ).map((e) => e.id),
        <String>['p1'],
      );
      expect(
        VaultFilterSortEngine.applyGalleryFilterAndSort(
          items,
          filter: GalleryMediaFilter.videos,
          sortOrder: VaultSortOrder.dateNewest,
        ).map((e) => e.id),
        <String>['v1'],
      );
      expect(
        VaultFilterSortEngine.applyGalleryFilterAndSort(
          items,
          filter: GalleryMediaFilter.all,
          sortOrder: VaultSortOrder.sizeSmallest,
        ).map((e) => e.id),
        <String>['p1', 'v1'],
      );
    });
  });
}
