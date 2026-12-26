import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kurs_converter/services/exchange_rate_service.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('kurs_rates_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('ExchangeRateService', () {
    test('fetches live rates from primary provider, converts, and caches to disk', () async {
      final primaryPayload = jsonEncode(<String, Object?>{
        'result': 'success',
        'time_last_update_unix': 1766700000,
        'rates': <String, num>{
          'USD': 1,
          'IDR': 16500,
          'EUR': 0.92,
          'SGD': 1.34,
          'GBP': 0.79,
          'JPY': 155.0,
          'MYR': 4.45,
        },
      });

      final service = ExchangeRateService(
        baseDirectory: tempDir,
        httpFetcher: (uri) async {
          expect(uri, ExchangeRateService.primaryEndpoint);
          return primaryPayload;
        },
      );

      await service.init();
      expect(service.source, ExchangeRateSource.fallback);

      final updated = await service.refreshRates();
      expect(updated, isTrue);
      expect(service.source, ExchangeRateSource.live);
      expect(service.providerName, 'ExchangeRate-API');
      expect(service.updatedAt, isNotNull);

      final usdToIdr = service.convert(
        amount: 2,
        fromCode: 'USD',
        toCode: 'IDR',
      );
      expect(usdToIdr.convertedAmount, closeTo(33000.0, 0.01));

      final eurToIdr = service.convert(
        amount: 1,
        fromCode: 'EUR',
        toCode: 'IDR',
      );
      expect(eurToIdr.convertedAmount, closeTo(16500 / 0.92, 0.01));

      // Fresh instance loads persisted disk cache cleanly without network.
      final offlineService = ExchangeRateService(
        baseDirectory: tempDir,
        httpFetcher: (_) => Future<String>.error(const SocketException('offline')),
      );
      await offlineService.init();
      expect(offlineService.source, ExchangeRateSource.cached);
      expect(offlineService.providerName, 'ExchangeRate-API');
      expect(
        offlineService
            .convert(amount: 1, fromCode: 'USD', toCode: 'IDR')
            .convertedAmount,
        closeTo(16500.0, 0.01),
      );
    });

    test('falls back to Frankfurter secondary endpoint when primary fails', () async {
      final frankfurterPayload = jsonEncode(<String, Object?>{
        'amount': 1.0,
        'base': 'USD',
        'date': '2026-12-26',
        'rates': <String, num>{
          'IDR': 16420.5,
          'EUR': 0.91,
          'SGD': 1.33,
          'JPY': 154.0,
        },
      });

      final visitedUris = <Uri>[];
      final service = ExchangeRateService(
        baseDirectory: tempDir,
        httpFetcher: (uri) async {
          visitedUris.add(uri);
          if (uri == ExchangeRateService.primaryEndpoint) {
            throw const SocketException('Primary unreachable');
          }
          return frankfurterPayload;
        },
      );

      final updated = await service.refreshRates();
      expect(updated, isTrue);
      expect(visitedUris, <Uri>[
        ExchangeRateService.primaryEndpoint,
        ExchangeRateService.secondaryEndpoint,
      ]);
      expect(service.providerName, 'Frankfurter (ECB)');
      expect(
        service
            .convert(amount: 1, fromCode: 'USD', toCode: 'IDR')
            .convertedAmount,
        closeTo(16420.5, 0.01),
      );
    });

    test('gracefully stays on fallback rates when offline', () async {
      final service = ExchangeRateService(
        baseDirectory: tempDir,
        httpFetcher: (_) => Future<String>.error(const SocketException('offline')),
      );

      await service.init();
      final updated = await service.refreshRates();
      expect(updated, isFalse);
      expect(service.source, ExchangeRateSource.fallback);
      expect(service.lastError, isNotNull);
      expect(
        service
            .convert(amount: 1, fromCode: 'USD', toCode: 'IDR')
            .convertedAmount,
        16000.0,
      );
    });
  });
}
