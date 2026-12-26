import 'package:intl/intl.dart';

import '../services/locale_service.dart';

class CurrencyInfo {
  final String code;
  final String name;
  final String nameId;
  final String symbol;
  final double rateToIdr;

  const CurrencyInfo({
    required this.code,
    required this.name,
    String? nameId,
    required this.symbol,
    required this.rateToIdr,
  }) : nameId = nameId ?? name;

  String localizedName(AppLanguage language) =>
      language == AppLanguage.id ? nameId : name;

  CurrencyInfo copyWithRate(double newRateToIdr) {
    return CurrencyInfo(
      code: code,
      name: name,
      nameId: nameId,
      symbol: symbol,
      rateToIdr: newRateToIdr,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CurrencyInfo &&
        other.code == code &&
        other.name == name &&
        other.nameId == nameId &&
        other.symbol == symbol &&
        other.rateToIdr == rateToIdr;
  }

  @override
  int get hashCode => Object.hash(code, name, nameId, symbol, rateToIdr);

  @override
  String toString() => 'CurrencyInfo($code, rateToIdr: $rateToIdr)';
}

class ConversionResult {
  final CurrencyInfo from;
  final CurrencyInfo to;
  final double amount;
  final double convertedAmount;
  final double unitRate;

  const ConversionResult({
    required this.from,
    required this.to,
    required this.amount,
    required this.convertedAmount,
    required this.unitRate,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ConversionResult &&
        other.from == from &&
        other.to == to &&
        other.amount == amount &&
        other.convertedAmount == convertedAmount &&
        other.unitRate == unitRate;
  }

  @override
  int get hashCode =>
      Object.hash(from, to, amount, convertedAmount, unitRate);

  @override
  String toString() =>
      'ConversionResult($amount ${from.code} -> $convertedAmount ${to.code})';
}

class CurrencyConverterEngine {
  CurrencyConverterEngine._();

  static const List<CurrencyInfo> supportedCurrencies = <CurrencyInfo>[
    CurrencyInfo(
      code: 'USD',
      name: 'US Dollar',
      nameId: 'Dolar AS',
      symbol: r'$',
      rateToIdr: 16000.0,
    ),
    CurrencyInfo(
      code: 'IDR',
      name: 'Indonesian Rupiah',
      nameId: 'Rupiah Indonesia',
      symbol: 'Rp',
      rateToIdr: 1.0,
    ),
    CurrencyInfo(
      code: 'EUR',
      name: 'Euro',
      nameId: 'Euro',
      symbol: '€',
      rateToIdr: 17400.0,
    ),
    CurrencyInfo(
      code: 'SGD',
      name: 'Singapore Dollar',
      nameId: 'Dolar Singapura',
      symbol: r'S$',
      rateToIdr: 11900.0,
    ),
    CurrencyInfo(
      code: 'GBP',
      name: 'British Pound',
      nameId: 'Poundsterling Inggris',
      symbol: '£',
      rateToIdr: 20300.0,
    ),
    CurrencyInfo(
      code: 'JPY',
      name: 'Japanese Yen',
      nameId: 'Yen Jepang',
      symbol: '¥',
      rateToIdr: 105.0,
    ),
    CurrencyInfo(
      code: 'AUD',
      name: 'Australian Dollar',
      nameId: 'Dolar Australia',
      symbol: r'A$',
      rateToIdr: 10500.0,
    ),
    CurrencyInfo(
      code: 'MYR',
      name: 'Malaysian Ringgit',
      nameId: 'Ringgit Malaysia',
      symbol: 'RM',
      rateToIdr: 3600.0,
    ),
    CurrencyInfo(
      code: 'CNY',
      name: 'Chinese Yuan',
      nameId: 'Yuan Tiongkok',
      symbol: 'CN¥',
      rateToIdr: 2220.0,
    ),
    CurrencyInfo(
      code: 'KRW',
      name: 'South Korean Won',
      nameId: 'Won Korea Selatan',
      symbol: '₩',
      rateToIdr: 11.6,
    ),
    CurrencyInfo(
      code: 'THB',
      name: 'Thai Baht',
      nameId: 'Baht Thailand',
      symbol: '฿',
      rateToIdr: 465.0,
    ),
    CurrencyInfo(
      code: 'SAR',
      name: 'Saudi Riyal',
      nameId: 'Riyal Arab Saudi',
      symbol: 'SAR',
      rateToIdr: 4260.0,
    ),
  ];

  static Map<String, double> get fallbackRatesToIdr => <String, double>{
        for (final currency in supportedCurrencies)
          currency.code: currency.rateToIdr,
      };

  static final Map<String, NumberFormat> _wholeFormats =
      <String, NumberFormat>{};
  static final Map<String, NumberFormat> _twoDecimalFormats =
      <String, NumberFormat>{};
  static final Map<String, NumberFormat> _upToTwoDecimalFormats =
      <String, NumberFormat>{};
  static final Map<String, NumberFormat> _tinyDecimalFormats =
      <String, NumberFormat>{};

  static NumberFormat _wholeFormatFor(String locale) =>
      _wholeFormats.putIfAbsent(locale, () => NumberFormat('#,##0', locale));

  static NumberFormat _twoDecimalFormatFor(String locale) =>
      _twoDecimalFormats.putIfAbsent(
        locale,
        () => NumberFormat('#,##0.00', locale),
      );

  static NumberFormat _upToTwoDecimalFormatFor(String locale) =>
      _upToTwoDecimalFormats.putIfAbsent(
        locale,
        () => NumberFormat('#,##0.##', locale),
      );

  static NumberFormat _tinyDecimalFormatFor(String locale) =>
      _tinyDecimalFormats.putIfAbsent(
        locale,
        () => NumberFormat('#,##0.######', locale),
      );

  static CurrencyInfo byCode(String code) {
    final normalized = code.trim().toUpperCase();
    for (final currency in supportedCurrencies) {
      if (currency.code == normalized) {
        return currency;
      }
    }
    throw ArgumentError.value(code, 'code', 'Unsupported currency code');
  }

  static double rateToIdrFor(
    String code, {
    Map<String, double>? ratesToIdrOverride,
  }) {
    final currency = byCode(code);
    if (currency.code == 'IDR') {
      return 1.0;
    }
    final override = ratesToIdrOverride?[currency.code];
    if (override != null && override.isFinite && override > 0) {
      return override;
    }
    return currency.rateToIdr;
  }

  static ConversionResult convert({
    required double amount,
    required String fromCode,
    required String toCode,
    Map<String, double>? ratesToIdrOverride,
  }) {
    final baseFrom = byCode(fromCode);
    final baseTo = byCode(toCode);
    final fromRate = rateToIdrFor(
      baseFrom.code,
      ratesToIdrOverride: ratesToIdrOverride,
    );
    final toRate = rateToIdrFor(
      baseTo.code,
      ratesToIdrOverride: ratesToIdrOverride,
    );
    final from = baseFrom.copyWithRate(fromRate);
    final to = baseTo.copyWithRate(toRate);
    final unitRate = from.code == to.code ? 1.0 : fromRate / toRate;
    final convertedAmount = amount * unitRate;

    return ConversionResult(
      from: from,
      to: to,
      amount: amount,
      convertedAmount: convertedAmount,
      unitRate: unitRate,
    );
  }

  static String formatAmount(
    double value,
    String currencyCode, {
    String locale = 'id_ID',
  }) {
    final currency = byCode(currencyCode);
    if (!value.isFinite) {
      return '${currency.symbol} 0';
    }

    final isNegative = value < 0;
    final absValue = value.abs();
    final isZeroDecimalCurrency = currency.code == 'IDR' ||
        currency.code == 'JPY' ||
        currency.code == 'KRW';

    final String formattedNumber;
    if (absValue == 0) {
      formattedNumber = isZeroDecimalCurrency
          ? _wholeFormatFor(locale).format(0)
          : _twoDecimalFormatFor(locale).format(0);
    } else if (isZeroDecimalCurrency) {
      final isNearlyWhole = (absValue - absValue.roundToDouble()).abs() < 1e-6;
      if (isNearlyWhole) {
        formattedNumber =
            _wholeFormatFor(locale).format(absValue.roundToDouble());
      } else if (absValue < 0.01) {
        formattedNumber = _tinyDecimalFormatFor(locale).format(absValue);
      } else {
        formattedNumber = _upToTwoDecimalFormatFor(locale).format(absValue);
      }
    } else if (absValue < 0.01) {
      formattedNumber = _tinyDecimalFormatFor(locale).format(absValue);
    } else {
      formattedNumber = _twoDecimalFormatFor(locale).format(absValue);
    }

    final prefix = isNegative ? '-' : '';
    return '$prefix${currency.symbol} $formattedNumber';
  }
}
