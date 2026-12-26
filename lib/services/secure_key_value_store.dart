import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Minimal key-value storage abstraction allowing services to persist secrets
/// via [FlutterSecureStorage] in production and an in-memory map in tests.
abstract class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  final FlutterSecureStorage _storage;

  FlutterSecureKeyValueStore([FlutterSecureStorage? storage])
      : _storage = storage ?? defaultSecureStorage;

  static const FlutterSecureStorage defaultSecureStorage =
      FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: true),
  );

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class InMemorySecureKeyValueStore implements SecureKeyValueStore {
  final Map<String, String> _values;

  InMemorySecureKeyValueStore([Map<String, String>? initialValues])
      : _values = Map<String, String>.from(initialValues ?? const {});

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}
