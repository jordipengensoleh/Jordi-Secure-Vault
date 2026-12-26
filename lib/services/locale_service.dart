import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'secure_key_value_store.dart';

enum AppLanguage {
  id(
    code: 'id',
    shortLabel: 'ID',
    nativeName: 'Bahasa Indonesia',
    numberLocale: 'id_ID',
  ),
  en(
    code: 'en',
    shortLabel: 'EN',
    nativeName: 'English',
    numberLocale: 'en_US',
  );

  final String code;
  final String shortLabel;
  final String nativeName;
  final String numberLocale;

  const AppLanguage({
    required this.code,
    required this.shortLabel,
    required this.nativeName,
    required this.numberLocale,
  });

  Locale get locale => Locale(code);

  static AppLanguage fromCode(String? code) {
    switch (code?.trim().toLowerCase()) {
      case 'en':
        return AppLanguage.en;
      case 'id':
      default:
        return AppLanguage.id;
    }
  }
}

class LocaleService extends ChangeNotifier {
  static const String _storageKey = 'kurs_converter_app_lang_v1';

  final SecureKeyValueStore _store;
  AppLanguage _language;
  bool _initialized = false;

  LocaleService({
    FlutterSecureStorage? storage,
    SecureKeyValueStore? store,
    AppLanguage initialLanguage = AppLanguage.id,
  })  : _store = store ?? FlutterSecureKeyValueStore(storage),
        _language = initialLanguage;

  factory LocaleService.inMemory({
    AppLanguage initialLanguage = AppLanguage.id,
  }) {
    return LocaleService(
      store: InMemorySecureKeyValueStore(<String, String>{
        _storageKey: initialLanguage.code,
      }),
      initialLanguage: initialLanguage,
    );
  }

  AppLanguage get language => _language;

  Locale get locale => _language.locale;

  bool get isInitialized => _initialized;

  Future<void> init() async {
    try {
      final stored = await _store.read(_storageKey);
      if (stored != null && stored.isNotEmpty) {
        final parsed = AppLanguage.fromCode(stored);
        if (parsed != _language) {
          _language = parsed;
          notifyListeners();
        }
      }
    } catch (_) {
      // Fall back to default language if secure storage fails.
    } finally {
      _initialized = true;
    }
  }

  Future<void> setLanguage(AppLanguage language) async {
    if (_language == language) {
      return;
    }
    _language = language;
    notifyListeners();
    try {
      await _store.write(_storageKey, language.code);
    } catch (_) {
      // Keep in-memory language change even if persistence fails.
    }
  }

  Future<void> toggleLanguage() {
    return setLanguage(
      _language == AppLanguage.id ? AppLanguage.en : AppLanguage.id,
    );
  }
}
