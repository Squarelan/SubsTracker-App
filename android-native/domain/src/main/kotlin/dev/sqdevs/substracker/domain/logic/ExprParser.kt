package dev.sqdevs.substracker.domain.logic

import kotlin.math.roundToLong

sealed interface ExprResult {
    data class Success(val value: Double, val formatted: String) : ExprResult
    data class Failure(val error: String) : ExprResult
}

/** Safe recursive-descent arithmetic parser. No eval; full-width symbols normalised. */
object ExprParser {
    fun normalize(input: String): String = buildString {
        for (ch in input) {
            when (ch) {
                '＋' -> append('+'); '－', '—', '–' -> append('-')
                '×', '＊' -> append('*'); '÷', '／' -> append('/')
                '（' -> append('('); '）' -> append(')'); '。' -> append('.')
                '，', ',' -> Unit
                in '０'..'９' -> append(('0' + (ch - '０')))
                '．' -> append('.')
                else -> if (!ch.isWhitespace()) append(ch)
            }
        }
    }

    fun roundTo2(value: Double): Double = kotlin.math.round(value * 100.0) / 100.0

    fun evaluate(rawInput: String): ExprResult {
        val normalized = normalize(rawInput)
        if (normalized.isEmpty()) return ExprResult.Failure("请输入金额或算式")
        return try {
            val parser = Parser(normalized)
            val value = parser.parseExpression()
            if (!parser.atEnd) return ExprResult.Failure("无法解析的字符: ${parser.peek()}")
            if (!value.isFinite()) return ExprResult.Failure("计算结果超出有效范围")
            val rounded = roundTo2(value)
            ExprResult.Success(rounded, String.format(java.util.Locale.US, "%.2f", rounded))
        } catch (e: ExprError) {
            ExprResult.Failure(e.message ?: "算式无效")
        }
    }

    private class ExprError(message: String) : Exception(message)

    private class Parser(private val input: String) {
        private var pos = 0
        val atEnd: Boolean get() = pos >= input.length
        fun peek(): String = if (atEnd) "" else input[pos].toString()
        private fun consume(): Char = input[pos++]

        fun parseExpression(): Double {
            var left = parseTerm()
            while (!atEnd && (peek() == "+" || peek() == "-")) {
                val op = consume()
                val right = parseTerm()
                left = if (op == '+') left + right else left - right
            }
            return left
        }

        private fun parseTerm(): Double {
            var left = parseUnary()
            while (!atEnd && (peek() == "*" || peek() == "/")) {
                val op = consume()
                val right = parseUnary()
                if (op == '*') left *= right else {
                    if (right == 0.0) throw ExprError("除数不能为 0")
                    left /= right
                }
            }
            return left
        }

        private fun parseUnary(): Double {
            if (!atEnd && (peek() == "+" || peek() == "-")) {
                val op = consume()
                val value = parseUnary()
                return if (op == '-') -value else value
            }
            return parsePrimary()
        }

        private fun parsePrimary(): Double {
            if (atEnd) throw ExprError("算式不完整")
            if (peek() == "(") {
                consume()
                val value = parseExpression()
                if (atEnd || peek() != ")") throw ExprError("括号未闭合")
                consume()
                return value
            }
            return parseNumber()
        }

        private fun parseNumber(): Double {
            val start = pos
            var hasDot = false
            while (!atEnd) {
                val ch = input[pos]
                if (ch in '0'..'9') pos++
                else if (ch == '.' && !hasDot) { hasDot = true; pos++ }
                else break
            }
            if (pos == start || (hasDot && pos == start + 1)) {
                throw ExprError(if (atEnd) "算式不完整" else "非法字符: ${peek()}")
            }
            val text = input.substring(start, pos)
            return text.toDoubleOrNull()?.takeIf { it.isFinite() } ?: throw ExprError("无效数字: $text")
        }
    }
}
