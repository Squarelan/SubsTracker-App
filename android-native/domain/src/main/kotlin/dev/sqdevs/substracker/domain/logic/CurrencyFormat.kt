package dev.sqdevs.substracker.domain.logic

import java.util.Locale
import kotlin.math.roundToInt

val currencySymbols: Map<String, String> = mapOf(
    "CNY" to "¥", "USD" to "$", "HKD" to "HK$", "TWD" to "NT$", "JPY" to "JP¥",
    "EUR" to "€", "GBP" to "£", "KRW" to "₩", "TRY" to "₺",
)

fun currencySymbol(currency: String = "CNY"): String {
    val code = currency.trim().uppercase()
    if (code.isEmpty()) return "¥"
    return currencySymbols[code] ?: "$code "
}

fun formatAmount(amount: Double?, currency: String = "CNY", withDecimal: Boolean = true): String {
    if (amount == null || amount.isNaN() || amount.isInfinite()) return ""
    val symbol = currencySymbol(currency)
    val fixed = if (withDecimal) String.format(Locale.US, "%.2f", amount) else amount.roundToInt().toString()
    return "$symbol$fixed"
}

fun formatExpiryCountdown(daysRemaining: Int): String = when {
    daysRemaining < 0 -> "已逾期 ${-daysRemaining} 天"
    daysRemaining == 0 -> "今天到期"
    daysRemaining == 1 -> "明天到期"
    else -> "剩余 $daysRemaining 天"
}
