import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/services/locale_service.dart';
import 'package:kurs_converter/services/pin_service.dart';
import 'package:kurs_converter/services/secure_key_value_store.dart';

void main() {
  group('LocaleService & AppStrings', () {
    test('defaults to Bahasa Indonesia and persists language switches', () async {
      final store = InMemorySecureKeyValueStore();
      final service = LocaleService(store: store);

      await service.init();
      expect(service.language, AppLanguage.id);
      expect(service.locale.languageCode, 'id');

      var notified = 0;
      service.addListener(() => notified++);

      await service.setLanguage(AppLanguage.en);
      expect(service.language, AppLanguage.en);
      expect(service.locale.languageCode, 'en');
      expect(notified, 1);

      // Reloading with the same store restores English.
      final reloaded = LocaleService(store: store);
      await reloaded.init();
      expect(reloaded.language, AppLanguage.en);

      await reloaded.toggleLanguage();
      expect(reloaded.language, AppLanguage.id);
    });

    test('provides distinct EN & ID strings and zero vault hints on converter', () {
      const idStrings = AppStrings(AppLanguage.id);
      const enStrings = AppStrings(AppLanguage.en);

      expect(idStrings.convertButton, 'Konversi');
      expect(enStrings.convertButton, 'Convert');
      expect(idStrings.vaultTitle, 'Brankas Galeri');
      expect(enStrings.vaultTitle, 'Private Vault');
      expect(idStrings.tabHiddenApps, 'Aplikasi');
      expect(enStrings.tabHiddenApps, 'Hidden Apps');

      // Converter public strings in both languages must never leak vault/PIN hints.
      for (final strings in <AppStrings>[idStrings, enStrings]) {
        final publicTexts = <String>[
          strings.appName,
          strings.converterHeaderTitle,
          strings.converterHeaderSubtitle,
          strings.amountInputLabel,
          strings.convertButton,
          strings.popularRatesTitle,
          strings.liveRateBadge,
          strings.cachedRateBadge,
          strings.offlineRateBadge,
        ].join(' ').toLowerCase();

        expect(publicTexts.contains('vault'), isFalse);
        expect(publicTexts.contains('brankas'), isFalse);
        expect(publicTexts.contains('pin'), isFalse);
      }

      // PIN validation errors translate cleanly for every error code.
      for (final code in PinValidationErrorCode.values) {
        final result = PinValidationResult.invalid('fallback', errorCode: code);
        expect(idStrings.pinErrorMessage(result), isNotEmpty);
        expect(enStrings.pinErrorMessage(result), isNotEmpty);
        expect(
          idStrings.pinErrorMessage(result),
          isNot(equals(enStrings.pinErrorMessage(result))),
        );
      }
    });
  });
}
