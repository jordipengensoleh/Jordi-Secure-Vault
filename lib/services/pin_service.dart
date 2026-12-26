import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'secure_key_value_store.dart';

enum PinValidationErrorCode {
  wrongOldPin,
  emptyNewPin,
  nonNumeric,
  invalidLength,
  mismatch,
}

class PinValidationResult {
  final bool isValid;
  final String? errorMessage;
  final PinValidationErrorCode? errorCode;

  const PinValidationResult.valid()
      : isValid = true,
        errorMessage = null,
        errorCode = null;

  const PinValidationResult.invalid(
    this.errorMessage, {
    this.errorCode,
  }) : isValid = false;
}

class PinService {
  static const String defaultPin = '123456';
  static const String _pinStorageKey = 'kurs_converter_vault_pin_v1';

  static final RegExp _digitsOnlyRegex = RegExp(r'^\d+$');

  final SecureKeyValueStore _store;

  PinService({
    FlutterSecureStorage? storage,
    SecureKeyValueStore? store,
  }) : _store = store ?? FlutterSecureKeyValueStore(storage);

  factory PinService.inMemory({String initialPin = defaultPin}) {
    return PinService(
      store: InMemorySecureKeyValueStore(<String, String>{
        _pinStorageKey: initialPin,
      }),
    );
  }

  Future<void> ensureInitialized() async {
    final existing = await _store.read(_pinStorageKey);
    if (existing == null || existing.isEmpty) {
      await _store.write(_pinStorageKey, defaultPin);
    }
  }

  Future<bool> verifyPin(String input) async {
    final candidate = input.trim();
    if (candidate.isEmpty) {
      return false;
    }

    var storedPin = await _store.read(_pinStorageKey);
    if (storedPin == null || storedPin.isEmpty) {
      await ensureInitialized();
      storedPin = await _store.read(_pinStorageKey) ?? defaultPin;
    }

    return _constantTimeEquals(candidate, storedPin);
  }

  PinValidationResult validateNewPin(String newPin, String confirmPin) {
    if (newPin.isEmpty) {
      return const PinValidationResult.invalid(
        'PIN baru tidak boleh kosong.',
        errorCode: PinValidationErrorCode.emptyNewPin,
      );
    }
    if (!_digitsOnlyRegex.hasMatch(newPin)) {
      return const PinValidationResult.invalid(
        'PIN hanya boleh berisi angka (0-9).',
        errorCode: PinValidationErrorCode.nonNumeric,
      );
    }
    if (newPin.length < 4 || newPin.length > 8) {
      return const PinValidationResult.invalid(
        'PIN harus terdiri dari 4 hingga 8 digit angka.',
        errorCode: PinValidationErrorCode.invalidLength,
      );
    }
    if (newPin != confirmPin) {
      return const PinValidationResult.invalid(
        'Konfirmasi PIN baru tidak cocok.',
        errorCode: PinValidationErrorCode.mismatch,
      );
    }
    return const PinValidationResult.valid();
  }

  Future<PinValidationResult> changePin({
    required String oldPin,
    required String newPin,
    required String confirmPin,
  }) async {
    final oldMatches = await verifyPin(oldPin);
    if (!oldMatches) {
      return const PinValidationResult.invalid(
        'PIN lama tidak sesuai.',
        errorCode: PinValidationErrorCode.wrongOldPin,
      );
    }

    final validation = validateNewPin(newPin, confirmPin);
    if (!validation.isValid) {
      return validation;
    }

    await _store.write(_pinStorageKey, newPin);
    return const PinValidationResult.valid();
  }

  static bool _constantTimeEquals(String a, String b) {
    final aBytes = utf8.encode(a);
    final bBytes = utf8.encode(b);
    var diff = aBytes.length ^ bBytes.length;
    final maxLen =
        aBytes.length > bBytes.length ? aBytes.length : bBytes.length;
    for (var i = 0; i < maxLen; i++) {
      final aByte = i < aBytes.length ? aBytes[i] : 0;
      final bByte = i < bBytes.length ? bBytes[i] : 0;
      diff |= aByte ^ bByte;
    }
    return diff == 0;
  }
}
