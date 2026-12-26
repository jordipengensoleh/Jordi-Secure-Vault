import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/currency_models.dart';

enum ExchangeRateSource {
  live,
  cached,
  fallback,
}

class ExchangeRateSnapshot {
  final Map<String, double> ratesToIdr;
  final DateTime? updatedAt;
  final ExchangeRateSource source;
  final String? providerName;

  const ExchangeRateSnapshot({
    required this.ratesToIdr,
    required this.updatedAt,
    required this.source,
    this.providerName,
  });

  factory ExchangeRateSnapshot.fallback() {
    return ExchangeRateSnapshot(
      ratesToIdr: Map<String, double>.unmodifiable(
        CurrencyConverterEngine.fallbackRatesToIdr,
      ),
      updatedAt: null,
      source: ExchangeRateSource.fallback,
      providerName: null,
    );
  }
}

typedef ExchangeRateHttpFetcher = Future<String> Function(Uri uri);

/// Fetches live HTTPS exchange rates with local JSON caching and graceful
/// offline fallback so Kurs Converter genuinely works out of the box.
class ExchangeRateService extends ChangeNotifier {
  static const String _cacheFileName = 'exchange_rates_cache.json';
  static const Duration _requestTimeout = Duration(seconds: 8);

  static final Uri primaryEndpoint =
      Uri.parse('https://open.er-api.com/v6/latest/USD');
  static final Uri secondaryEndpoint =
      Uri.parse('https://api.frankfurter.app/latest?from=USD');

  final Directory? baseDirectory;
  final ExchangeRateHttpFetcher _httpFetcher;
  final bool autoFetchOnLaunch;

  ExchangeRateSnapshot _snapshot = ExchangeRateSnapshot.fallback();
  bool _isRefreshing = false;
  String? _lastError;
  bool _initialized = false;

  ExchangeRateService({
    this.baseDirectory,
    ExchangeRateHttpFetcher? httpFetcher,
    this.autoFetchOnLaunch = true,
  }) : _httpFetcher = httpFetcher ?? _defaultHttpGet;

  ExchangeRateSnapshot get snapshot => _snapshot;

  Map<String, double> get ratesToIdr => _snapshot.ratesToIdr;

  ExchangeRateSource get source => _snapshot.source;

  DateTime? get updatedAt => _snapshot.updatedAt;

  String? get providerName => _snapshot.providerName;

  bool get isRefreshing => _isRefreshing;

  String? get lastError => _lastError;

  bool get isInitialized => _initialized;

  Future<void> init() async {
    try {
      final cached = await _loadCachedSnapshot();
      if (cached != null) {
        _snapshot = cached;
        notifyListeners();
      }
    } catch (_) {
      // Ignore corrupt cache and stay on fallback rates.
    } finally {
      _initialized = true;
    }
  }

  /// Fetches fresh exchange rates from the primary HTTPS provider and falls
  /// back to the secondary provider if needed. Returns `true` on live update.
  Future<bool> refreshRates() async {
    if (_isRefreshing) {
      return false;
    }

    _isRefreshing = true;
    _lastError = null;
    notifyListeners();

    final errors = <String>[];
    final providers = <({Uri uri, String name})>[
      (uri: primaryEndpoint, name: 'ExchangeRate-API'),
      (uri: secondaryEndpoint, name: 'Frankfurter (ECB)'),
    ];

    try {
      for (final provider in providers) {
        try {
          final body = await _httpFetcher(provider.uri);
          final parsed = parseRatesFromUsdJson(body);
          if (parsed != null) {
            final now = DateTime.now().toUtc();
            _snapshot = ExchangeRateSnapshot(
              ratesToIdr: Map<String, double>.unmodifiable(parsed.ratesToIdr),
              updatedAt: parsed.providerTimestampUtc ?? now,
              source: ExchangeRateSource.live,
              providerName: provider.name,
            );
            _lastError = null;
            await _saveCachedSnapshot(_snapshot);
            return true;
          }
          errors.add('${provider.name}: invalid payload');
        } catch (e) {
          errors.add('${provider.name}: $e');
        }
      }

      _lastError = errors.join(' | ');
      return false;
    } finally {
      _isRefreshing = false;
      notifyListeners();
    }
  }

  ConversionResult convert({
    required double amount,
    required String fromCode,
    required String toCode,
  }) {
    return CurrencyConverterEngine.convert(
      amount: amount,
      fromCode: fromCode,
      toCode: toCode,
      ratesToIdrOverride: _snapshot.ratesToIdr,
    );
  }

  /// Parses either `open.er-api.com` (`{"result":"success","rates":{...}}`)
  /// or `api.frankfurter.app` (`{"base":"USD","date":"YYYY-MM-DD","rates":{...}}`)
  /// into a complete `rateToIdr` map for all supported currencies.
  static ({Map<String, double> ratesToIdr, DateTime? providerTimestampUtc})?
      parseRatesFromUsdJson(String jsonBody) {
    final dynamic decoded = jsonDecode(jsonBody);
    if (decoded is! Map<String, dynamic>) {
      return null;
    }

    final rawRates = decoded['rates'];
    if (rawRates is! Map) {
      return null;
    }

    final usdToIdr = _readPositiveDouble(rawRates['IDR']);
    if (usdToIdr == null) {
      return null;
    }

    final result = <String, double>{
      ...CurrencyConverterEngine.fallbackRatesToIdr,
      'IDR': 1.0,
      'USD': usdToIdr,
    };

    var updatedCount = 1; // USD already updated
    for (final currency in CurrencyConverterEngine.supportedCurrencies) {
      if (currency.code == 'IDR' || currency.code == 'USD') {
        continue;
      }
      final usdToCurrency = _readPositiveDouble(rawRates[currency.code]);
      if (usdToCurrency != null) {
        result[currency.code] = usdToIdr / usdToCurrency;
        updatedCount++;
      }
    }

    if (updatedCount < 3) {
      return null;
    }

    DateTime? timestampUtc;
    final unixSeconds = decoded['time_last_update_unix'];
    if (unixSeconds is num && unixSeconds > 0) {
      timestampUtc = DateTime.fromMillisecondsSinceEpoch(
        unixSeconds.toInt() * 1000,
        isUtc: true,
      );
    } else if (decoded['date'] is String) {
      final parsedDate = DateTime.tryParse(decoded['date'] as String);
      if (parsedDate != null) {
        timestampUtc = parsedDate.toUtc();
      }
    }

    return (ratesToIdr: result, providerTimestampUtc: timestampUtc);
  }

  static double? _readPositiveDouble(Object? value) {
    if (value is num) {
      final doubleValue = value.toDouble();
      if (doubleValue.isFinite && doubleValue > 0) {
        return doubleValue;
      }
    }
    return null;
  }

  Future<File> _resolveCacheFile() async {
    final dir = baseDirectory ?? await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, _cacheFileName));
  }

  Future<ExchangeRateSnapshot?> _loadCachedSnapshot() async {
    final file = await _resolveCacheFile();
    if (!await file.exists()) {
      return null;
    }
    final raw = await file.readAsString();
    final dynamic decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      return null;
    }
    final dynamic rawRates = decoded['ratesToIdr'];
    if (rawRates is! Map) {
      return null;
    }

    final rates = <String, double>{
      ...CurrencyConverterEngine.fallbackRatesToIdr,
    };
    var validCount = 0;
    for (final entry in rawRates.entries) {
      final code = entry.key.toString().toUpperCase();
      final val = _readPositiveDouble(entry.value);
      if (val != null && rates.containsKey(code)) {
        rates[code] = val;
        validCount++;
      }
    }
    rates['IDR'] = 1.0;

    if (validCount < 2) {
      return null;
    }

    DateTime? updatedAt;
    if (decoded['updatedAt'] is String) {
      updatedAt = DateTime.tryParse(decoded['updatedAt'] as String)?.toUtc();
    }

    return ExchangeRateSnapshot(
      ratesToIdr: Map<String, double>.unmodifiable(rates),
      updatedAt: updatedAt,
      source: ExchangeRateSource.cached,
      providerName: decoded['providerName'] as String?,
    );
  }

  Future<void> _saveCachedSnapshot(ExchangeRateSnapshot snapshot) async {
    try {
      final file = await _resolveCacheFile();
      await file.parent.create(recursive: true);
      final payload = jsonEncode(<String, Object?>{
        'ratesToIdr': snapshot.ratesToIdr,
        'updatedAt': snapshot.updatedAt?.toUtc().toIso8601String(),
        'providerName': snapshot.providerName,
      });
      final tmpFile = File('${file.path}.tmp');
      await tmpFile.writeAsString(payload, flush: true);
      if (await file.exists()) {
        await file.delete();
      }
      await tmpFile.rename(file.path);
    } catch (_) {
      // Cache persistence failure should not disrupt live rates in memory.
    }
  }

  static Future<String> _defaultHttpGet(Uri uri) async {
    final client = HttpClient()..connectionTimeout = _requestTimeout;
    try {
      final request = await client.getUrl(uri).timeout(_requestTimeout);
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.userAgentHeader, 'KursConverter/1.1.0');
      final response = await request.close().timeout(_requestTimeout);
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException(
          'HTTP ${response.statusCode}',
          uri: uri,
        );
      }
      return await response.transform(utf8.decoder).join().timeout(
            _requestTimeout,
          );
    } finally {
      client.close(force: true);
    }
  }
}
