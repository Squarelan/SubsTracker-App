import Foundation

/// Exact 9-currency formatting parity with `lib/core/domain/currency_format.dart`.
public enum CurrencyFormat {
    public static let symbols: [String: String] = [
        "CNY": "¥",
        "USD": "$",
        "HKD": "HK$",
        "TWD": "NT$",
        "JPY": "JP¥",
        "EUR": "€",
        "GBP": "£",
        "KRW": "₩",
        "TRY": "₺"
    ]

    public static func symbol(for currency: String = "CNY") -> String {
        let code = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if code.isEmpty { return "¥" }
        return symbols[code] ?? "\(code) "
    }

    public static func format(_ amount: Double?, currency: String = "CNY", withDecimal: Bool = true) -> String {
        guard let amount, !amount.isNaN, !amount.isInfinite else { return "" }
        let sym = symbol(for: currency)
        if withDecimal {
            return "\(sym)\(String(format: "%.2f", amount))"
        }
        return "\(sym)\(Int(amount.rounded()))"
    }
}
