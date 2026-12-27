import 'dart:async';

import 'package:flutter/services.dart';
import 'package:kurs_converter/l10n/app_localizations.dart';
import 'package:kurs_converter/models/currency_models.dart';
import 'package:kurs_converter/screens/vault_home_screen.dart';
import 'package:kurs_converter/services/app_services.dart';
import 'package:kurs_converter/services/exchange_rate_service.dart';
import 'package:kurs_converter/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Public currency converter screen ("Kurs Converter") with live HTTPS rates,
/// offline fallback caching, instant EN/ID switching, and clean camouflage.
class ConverterScreen extends StatefulWidget {
  const ConverterScreen({
    super.key,
    required this.services,
    this.vaultBuilder,
  });

  final AppServices services;
  final WidgetBuilder? vaultBuilder;

  @override
  State<ConverterScreen> createState() => _ConverterScreenState();
}

class _ConverterScreenState extends State<ConverterScreen> {
  static const List<String> _popularCodes = <String>[
    'USD',
    'EUR',
    'SGD',
    'GBP',
    'JPY',
    'MYR',
    'AUD',
  ];

  final TextEditingController _amountController = TextEditingController();
  final FocusNode _amountFocusNode = FocusNode();

  String _fromCode = 'USD';
  String _toCode = 'IDR';
  ConversionResult? _lastResult;
  bool _isProcessing = false;

  @override
  void initState() {
    super.initState();
    _amountController.addListener(_onInputChanged);
    widget.services.exchangeRateService.addListener(_onRatesUpdated);
    widget.services.localeService.addListener(_onLocaleUpdated);

    if (widget.services.exchangeRateService.autoFetchOnLaunch &&
        widget.services.exchangeRateService.source != ExchangeRateSource.live) {
      unawaited(widget.services.exchangeRateService.refreshRates());
    }
  }

  @override
  void dispose() {
    widget.services.exchangeRateService.removeListener(_onRatesUpdated);
    widget.services.localeService.removeListener(_onLocaleUpdated);
    _amountController
      ..removeListener(_onInputChanged)
      ..dispose();
    _amountFocusNode.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _onLocaleUpdated() {
    if (mounted) {
      setState(() {});
    }
  }

  void _onRatesUpdated() {
    if (!mounted) return;
    setState(() {
      if (_lastResult != null) {
        _lastResult = widget.services.exchangeRateService.convert(
          amount: _lastResult!.amount,
          fromCode: _fromCode,
          toCode: _toCode,
        );
      }
    });
  }

  Future<void> _handleManualRefresh({bool showFeedback = true}) async {
    final s = AppStrings(widget.services.localeService.language);
    final updated = await widget.services.exchangeRateService.refreshRates();
    if (!mounted || !showFeedback) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            updated ? s.ratesUpdatedSuccess : s.ratesUpdateFailed,
          ),
        ),
      );
  }

  double _parseAmount(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 0.0;
    }

    final hasComma = trimmed.contains(',');
    final hasDot = trimmed.contains('.');
    String normalized;

    if (hasComma && hasDot) {
      final lastComma = trimmed.lastIndexOf(',');
      final lastDot = trimmed.lastIndexOf('.');
      if (lastComma > lastDot) {
        normalized = trimmed.replaceAll('.', '').replaceAll(',', '.');
      } else {
        normalized = trimmed.replaceAll(',', '');
      }
    } else if (hasComma) {
      final commaCount = ','.allMatches(trimmed).length;
      normalized = commaCount > 1
          ? trimmed.replaceAll(',', '')
          : trimmed.replaceAll(',', '.');
    } else if (hasDot) {
      final dotCount = '.'.allMatches(trimmed).length;
      normalized = dotCount > 1 ? trimmed.replaceAll('.', '') : trimmed;
    } else {
      normalized = trimmed;
    }

    final parsed = double.tryParse(normalized);
    if (parsed == null || parsed.isNaN || parsed.isInfinite || parsed < 0) {
      return 0.0;
    }
    return parsed;
  }

  Future<void> _handleConvert() async {
    if (_isProcessing) {
      return;
    }
    setState(() {
      _isProcessing = true;
    });

    try {
      final rawInput = _amountController.text.trim();
      final isUnlockedAccess = await widget.services.pinService.verifyPin(
        rawInput,
      );
      if (!mounted) {
        return;
      }

      if (isUnlockedAccess) {
        _amountController.clear();
        _amountFocusNode.unfocus();
        setState(() {
          _lastResult = null;
          _isProcessing = false;
        });
        widget.services.autoLockService.markUnlocked();
        final destinationBuilder =
            widget.vaultBuilder ??
            (_) => VaultHomeScreen(services: widget.services);
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: destinationBuilder),
        );
        return;
      }

      final amount = _parseAmount(rawInput);
      final result = widget.services.exchangeRateService.convert(
        amount: amount,
        fromCode: _fromCode,
        toCode: _toCode,
      );
      _amountFocusNode.unfocus();
      setState(() {
        _lastResult = result;
      });
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
        });
      }
    }
  }

  void _swapCurrencies() {
    setState(() {
      final previousFrom = _fromCode;
      _fromCode = _toCode;
      _toCode = previousFrom;
      if (_lastResult != null) {
        _lastResult = widget.services.exchangeRateService.convert(
          amount: _lastResult!.amount,
          fromCode: _fromCode,
          toCode: _toCode,
        );
      }
    });
  }

  void _selectPopularPair(String fromCode) {
    setState(() {
      _fromCode = fromCode;
      _toCode = 'IDR';
      if (_lastResult != null) {
        _lastResult = widget.services.exchangeRateService.convert(
          amount: _lastResult!.amount,
          fromCode: _fromCode,
          toCode: _toCode,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings(widget.services.localeService.language);
    final rateService = widget.services.exchangeRateService;
    final fromCurrency = CurrencyConverterEngine.byCode(_fromCode);
    final currencies = CurrencyConverterEngine.supportedCurrencies;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.currency_exchange_rounded,
                size: 20,
                color: Colors.white,
              ),
            ),
            const SizedBox(width: 12),
            Text(s.appName),
          ],
        ),
        actions: [
          IconButton(
            key: const Key('refresh_rates_button'),
            tooltip: s.refreshRatesTooltip,
            onPressed: rateService.isRefreshing
                ? null
                : () => _handleManualRefresh(),
            icon: rateService.isRefreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: Tooltip(
                message: s.switchLanguageTooltip,
                child: InkWell(
                  key: const Key('language_toggle_button'),
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => widget.services.localeService.toggleLanguage(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.language_rounded,
                          size: 15,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          s.language.shortLabel,
                          key: const Key('language_toggle_label'),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          color: AppTheme.primaryBlue,
          onRefresh: () => _handleManualRefresh(),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildRateStatusBanner(s, rateService),
                const SizedBox(height: 14),
                _buildConverterCard(s, fromCurrency, currencies),
                if (_lastResult != null) ...[
                  const SizedBox(height: 16),
                  _buildResultCard(s, _lastResult!),
                ],
                const SizedBox(height: 20),
                _buildPopularRatesCard(s),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRateStatusBanner(
    AppStrings s,
    ExchangeRateService rateService,
  ) {
    final ExchangeRateSource source = rateService.source;
    final Color badgeColor;
    final Color badgeBg;
    switch (source) {
      case ExchangeRateSource.live:
        badgeColor = AppTheme.successGreen;
        badgeBg = AppTheme.successBackground;
      case ExchangeRateSource.cached:
        badgeColor = AppTheme.primaryBlue;
        badgeBg = AppTheme.surfaceSoftBlue;
      case ExchangeRateSource.fallback:
        badgeColor = const Color(0xFFB45309);
        badgeBg = const Color(0xFFFEF3C7);
    }

    return Container(
      key: const Key('rate_status_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.borderColor),
      ),
      child: Row(
        children: [
          Container(
            key: const Key('rate_source_badge'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: badgeBg,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: badgeColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  rateService.isRefreshing
                      ? s.updatingRatesLabel
                      : s.rateSourceLabel(source),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: badgeColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              s.lastUpdatedLabel(
                rateService.updatedAt,
                rateService.providerName,
              ),
              key: const Key('rate_updated_text'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: const TextStyle(
                fontSize: 11,
                color: AppTheme.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConverterCard(
    AppStrings s,
    CurrencyInfo fromCurrency,
    List<CurrencyInfo> currencies,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.calculate_outlined,
                  color: AppTheme.primaryBlue,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  s.converterHeaderTitle,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              s.converterHeaderSubtitle,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 18),
            TextField(
              key: const Key('amount_input'),
              controller: _amountController,
              focusNode: _amountFocusNode,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              textInputAction: TextInputAction.done,
              inputFormatters: <TextInputFormatter>[
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary,
              ),
              decoration: InputDecoration(
                labelText: s.amountInputLabel,
                hintText: '0',
                prefixIcon: Padding(
                  padding: const EdgeInsets.only(left: 14, right: 8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        fromCurrency.symbol,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primaryBlue,
                        ),
                      ),
                    ],
                  ),
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 42,
                  minHeight: 42,
                ),
                suffixIcon: _amountController.text.isNotEmpty
                    ? IconButton(
                        key: const Key('clear_amount_button'),
                        tooltip: s.clearAmountTooltip,
                        icon: const Icon(
                          Icons.close_rounded,
                          color: AppTheme.textSecondary,
                        ),
                        onPressed: () {
                          _amountController.clear();
                        },
                      )
                    : null,
              ),
              onSubmitted: (_) => _handleConvert(),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: _buildCurrencyDropdown(
                    s: s,
                    fieldKey: const Key('from_currency_dropdown'),
                    label: s.fromCurrencyLabel,
                    selectedCode: _fromCode,
                    currencies: currencies,
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        _fromCode = value;
                      });
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(
                    left: 8,
                    right: 8,
                    bottom: 4,
                  ),
                  child: Material(
                    color: AppTheme.surfaceSoftBlue,
                    shape: const CircleBorder(),
                    child: IconButton(
                      key: const Key('swap_currencies_button'),
                      tooltip: s.swapCurrenciesTooltip,
                      onPressed: _swapCurrencies,
                      icon: const Icon(
                        Icons.swap_horiz_rounded,
                        color: AppTheme.primaryBlue,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: _buildCurrencyDropdown(
                    s: s,
                    fieldKey: const Key('to_currency_dropdown'),
                    label: s.toCurrencyLabel,
                    selectedCode: _toCode,
                    currencies: currencies,
                    onChanged: (value) {
                      if (value == null) return;
                      setState(() {
                        _toCode = value;
                      });
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const Key('convert_button'),
                onPressed: _isProcessing ? null : _handleConvert,
                child: _isProcessing
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : Text(s.convertButton),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCurrencyDropdown({
    required AppStrings s,
    required Key fieldKey,
    required String label,
    required String selectedCode,
    required List<CurrencyInfo> currencies,
    required ValueChanged<String?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 6),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary,
            ),
          ),
        ),
        DropdownButtonFormField<String>(
          key: fieldKey,
          initialValue: selectedCode,
          isExpanded: true,
          decoration: const InputDecoration(
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          ),
          selectedItemBuilder: (context) => currencies
              .map(
                (currency) => Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '${currency.code} (${currency.symbol})',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
              )
              .toList(),
          items: currencies
              .map(
                (currency) => DropdownMenuItem<String>(
                  value: currency.code,
                  child: Text(
                    '${currency.code} - ${s.currencyName(currency)}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              )
              .toList(),
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _buildResultCard(AppStrings s, ConversionResult result) {
    final numberLocale = s.language.numberLocale;
    final formattedFrom = CurrencyConverterEngine.formatAmount(
      result.amount,
      result.from.code,
      locale: numberLocale,
    );
    final formattedTo = CurrencyConverterEngine.formatAmount(
      result.convertedAmount,
      result.to.code,
      locale: numberLocale,
    );
    final formattedUnitRate = CurrencyConverterEngine.formatAmount(
      result.unitRate,
      result.to.code,
      locale: numberLocale,
    );

    return Card(
      key: const Key('conversion_result_card'),
      color: AppTheme.surfaceSoftBlue,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppTheme.primaryBlue.withValues(alpha: 0.25)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    s.conversionResultLabel,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryBlue,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  '${result.from.code} → ${result.to.code}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '$formattedFrom ${result.from.code} =',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              formattedTo,
              key: const Key('converted_amount_text'),
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: AppTheme.primaryBlue,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(
                  Icons.trending_flat_rounded,
                  size: 16,
                  color: AppTheme.textSecondary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '1 ${result.from.code} = $formattedUnitRate',
                    key: const Key('unit_rate_text'),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPopularRatesCard(AppStrings s) {
    final numberLocale = s.language.numberLocale;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.bar_chart_rounded,
                  color: AppTheme.primaryBlue,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.popularRatesTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceBackground,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.borderColor),
                  ),
                  child: Text(
                    s.toIdrBadge,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _popularCodes.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final code = _popularCodes[index];
                final currency = CurrencyConverterEngine.byCode(code);
                final rateResult = widget.services.exchangeRateService.convert(
                  amount: 1,
                  fromCode: code,
                  toCode: 'IDR',
                );
                final formattedIdr = CurrencyConverterEngine.formatAmount(
                  rateResult.convertedAmount,
                  'IDR',
                  locale: numberLocale,
                );

                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _selectPopularPair(code),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 4,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceSoftBlue,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            currency.code,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.primaryBlue,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '1 ${currency.code}',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                              Text(
                                s.currencyName(currency),
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          formattedIdr,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
