import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/models/currency_models.dart';
import 'package:kurs_converter/models/vault_item.dart';

void main() {
  group('CurrencyConverterEngine', () {
    test('contains all required currencies with expected static IDR rates', () {
      expect(CurrencyConverterEngine.byCode('USD').rateToIdr, 16000.0);
      expect(CurrencyConverterEngine.byCode('IDR').rateToIdr, 1.0);
      expect(CurrencyConverterEngine.byCode('EUR').rateToIdr, 17400.0);
      expect(CurrencyConverterEngine.byCode('SGD').rateToIdr, 11900.0);
      expect(CurrencyConverterEngine.byCode('GBP').rateToIdr, 20300.0);
      expect(CurrencyConverterEngine.byCode('JPY').rateToIdr, 105.0);
      expect(CurrencyConverterEngine.byCode('AUD').rateToIdr, 10500.0);
      expect(CurrencyConverterEngine.byCode('MYR').rateToIdr, 3600.0);
    });

    test('byCode normalizes casing/whitespace and throws on unknown codes', () {
      expect(CurrencyConverterEngine.byCode(' usd ').code, 'USD');
      expect(CurrencyConverterEngine.byCode('idr').symbol, 'Rp');
      expect(
        () => CurrencyConverterEngine.byCode('XYZ'),
        throwsArgumentError,
      );
    });

    test('converts USD, EUR, SGD, and cross-rates accurately', () {
      final usdToIdr = CurrencyConverterEngine.convert(
        amount: 10,
        fromCode: 'USD',
        toCode: 'IDR',
      );
      expect(usdToIdr.unitRate, 16000.0);
      expect(usdToIdr.convertedAmount, 160000.0);

      final eurToIdr = CurrencyConverterEngine.convert(
        amount: 2.5,
        fromCode: 'EUR',
        toCode: 'IDR',
      );
      expect(eurToIdr.convertedAmount, 43500.0);

      final idrToUsd = CurrencyConverterEngine.convert(
        amount: 32000,
        fromCode: 'IDR',
        toCode: 'USD',
      );
      expect(idrToUsd.convertedAmount, closeTo(2.0, 1e-9));

      final gbpToSgd = CurrencyConverterEngine.convert(
        amount: 100,
        fromCode: 'GBP',
        toCode: 'SGD',
      );
      expect(gbpToSgd.unitRate, closeTo(20300.0 / 11900.0, 1e-9));
      expect(gbpToSgd.convertedAmount, closeTo(100 * 20300.0 / 11900.0, 1e-9));

      final same = CurrencyConverterEngine.convert(
        amount: 42.5,
        fromCode: 'USD',
        toCode: 'USD',
      );
      expect(same.unitRate, 1.0);
      expect(same.convertedAmount, 42.5);
    });

    test('formats amounts cleanly for IDR, JPY, standard, tiny, and negative values', () {
      expect(CurrencyConverterEngine.formatAmount(16000, 'IDR'), 'Rp 16.000');
      expect(CurrencyConverterEngine.formatAmount(160000, 'IDR'), 'Rp 160.000');
      expect(CurrencyConverterEngine.formatAmount(0, 'IDR'), 'Rp 0');
      expect(CurrencyConverterEngine.formatAmount(-16000, 'IDR'), '-Rp 16.000');
      expect(CurrencyConverterEngine.formatAmount(105, 'JPY'), '¥ 105');
      expect(CurrencyConverterEngine.formatAmount(1, 'USD'), r'$ 1,00');
      expect(CurrencyConverterEngine.formatAmount(1234.5, 'USD'), r'$ 1.234,50');
      expect(
        CurrencyConverterEngine.formatAmount(1 / 16000, 'USD'),
        r'$ 0,000063',
      );
      expect(
        CurrencyConverterEngine.formatAmount(double.nan, 'USD'),
        r'$ 0',
      );
    });
  });

  group('VaultItem and VaultStorageStats models', () {
    test('VaultCategory and VaultMediaType parse cleanly', () {
      expect(VaultCategory.fromFolderName('pribadi'), VaultCategory.pribadi);
      expect(VaultCategory.fromFolderName(' OTHER '), VaultCategory.other);
      expect(
        () => VaultCategory.fromFolderName('unknown'),
        throwsArgumentError,
      );

      expect(VaultMediaType.fromString('image'), VaultMediaType.image);
      expect(VaultMediaType.fromString('VIDEO'), VaultMediaType.video);
      expect(() => VaultMediaType.fromString('audio'), throwsArgumentError);
    });

    test('VaultItem serializes to JSON, deserializes, and supports copyWith', () {
      final now = DateTime.utc(2026, 12, 26, 10, 30, 0);
      final item = VaultItem(
        id: 'item-1',
        originalName: 'IMG_001.jpg',
        mimeType: 'image/jpeg',
        encryptedFileName: 'item-1.dat',
        ivBase64: 'AAAAAAAAAAAAAAAAAAAAAA==',
        encryptedThumbName: 'item-1.thumb.dat',
        thumbIvBase64: 'BBBBBBBBBBBBBBBBBBBBBB==',
        mediaType: VaultMediaType.image,
        category: VaultCategory.pribadi,
        originalSizeBytes: 2048,
        encryptedSizeBytes: 2048,
        width: 1920,
        height: 1080,
        durationMs: 0,
        importedAt: now,
      );

      final roundTrip = VaultItem.fromJson(item.toJson());
      expect(roundTrip, item);

      final moved = item.copyWith(
        category: VaultCategory.other,
        encryptedThumbName: null,
        thumbIvBase64: null,
      );
      expect(moved.category, VaultCategory.other);
      expect(moved.encryptedThumbName, isNull);
      expect(moved.thumbIvBase64, isNull);
      expect(moved.id, item.id);
    });

    test('VaultStorageStats.formatBytes formats sizes cleanly', () {
      expect(VaultStorageStats.formatBytes(0), '0 B');
      expect(VaultStorageStats.formatBytes(-10), '0 B');
      expect(VaultStorageStats.formatBytes(512), '512 B');
      expect(VaultStorageStats.formatBytes(1024), '1.0 KB');
      expect(VaultStorageStats.formatBytes(1536), '1.5 KB');
      expect(VaultStorageStats.formatBytes(1024 * 1024), '1.0 MB');
      expect(
        VaultStorageStats.formatBytes((1.25 * 1024 * 1024 * 1024).round()),
        '1.25 GB',
      );
    });
  });
}
