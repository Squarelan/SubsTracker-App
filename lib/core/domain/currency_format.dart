/// 与主仓 src/core/currency-format.js 严格一致的 9 币种格式化工具。
const Map<String, String> currencySymbols = {
  'CNY': '¥',
  'USD': '\$',
  'HKD': 'HK\$',
  'TWD': 'NT\$',
  'JPY': 'JP¥',
  'EUR': '€',
  'GBP': '£',
  'KRW': '₩',
  'TRY': '₺',
};

String getCurrencySymbol([String currency = 'CNY']) {
  final code = currency.trim().toUpperCase();
  if (code.isEmpty) return currencySymbols['CNY']!;
  return currencySymbols[code] ?? '$code ';
}

String formatAmount(
  num? amount, {
  String currency = 'CNY',
  bool withDecimal = true,
}) {
  if (amount == null || amount.isNaN || amount.isInfinite) return '';
  final symbol = getCurrencySymbol(currency);
  final fixed = withDecimal
      ? amount.toDouble().toStringAsFixed(2)
      : amount.round().toString();
  return '$symbol$fixed';
}
