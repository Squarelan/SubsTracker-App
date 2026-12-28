import Foundation

public struct ExprResult: Equatable, Sendable {
    public let ok: Bool
    public let value: Double?
    public let formatted: String?
    public let error: String?

    public static func success(_ value: Double) -> ExprResult {
        guard value.isFinite else {
            return .failure("计算结果无效")
        }
        let rounded = (value * 100).rounded() / 100
        let normalized = abs(rounded) < 1e-9 ? 0.0 : rounded
        return ExprResult(
            ok: true,
            value: normalized,
            formatted: String(format: "%.2f", normalized),
            error: nil
        )
    }

    public static func failure(_ message: String) -> ExprResult {
        ExprResult(ok: false, value: nil, formatted: nil, error: message)
    }
}

/// Safe recursive-descent arithmetic expression evaluator (`+ - * / × ÷ ()` and decimals).
public enum ExprParser {
    public static func evaluate(_ raw: String) -> ExprResult {
        let cleaned = raw
            .replacingOccurrences(of: "×", with: "*")
            .replacingOccurrences(of: "÷", with: "/")
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
            .replacingOccurrences(of: ",", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty else {
            return .failure("请输入金额或算式")
        }

        var parser = Parser(chars: Array(cleaned))
        do {
            let value = try parser.parseExpression()
            parser.skipWhitespace()
            if !parser.isAtEnd {
                return .failure("算式包含无法识别的字符")
            }
            return .success(value)
        } catch let err as ParseError {
            return .failure(err.message)
        } catch {
            return .failure("算式格式错误")
        }
    }

    private struct ParseError: Error {
        let message: String
    }

    private struct Parser {
        let chars: [Character]
        var index: Int = 0

        var isAtEnd: Bool { index >= chars.count }

        mutating func skipWhitespace() {
            while !isAtEnd && chars[index].isWhitespace {
                index += 1
            }
        }

        mutating func peek() -> Character? {
            skipWhitespace()
            return isAtEnd ? nil : chars[index]
        }

        mutating func parseExpression() throws -> Double {
            var left = try parseTerm()
            while let op = peek(), op == "+" || op == "-" {
                index += 1
                let right = try parseTerm()
                left = (op == "+") ? (left + right) : (left - right)
            }
            return left
        }

        mutating func parseTerm() throws -> Double {
            var left = try parseFactor()
            while let op = peek(), op == "*" || op == "/" {
                index += 1
                let right = try parseFactor()
                if op == "/" {
                    if abs(right) < 1e-12 {
                        throw ParseError(message: "除数不能为 0")
                    }
                    left /= right
                } else {
                    left *= right
                }
            }
            return left
        }

        mutating func parseFactor() throws -> Double {
            guard let ch = peek() else {
                throw ParseError(message: "算式不完整")
            }
            if ch == "+" {
                index += 1
                return try parseFactor()
            }
            if ch == "-" {
                index += 1
                return -(try parseFactor())
            }
            if ch == "(" {
                index += 1
                let val = try parseExpression()
                guard peek() == ")" else {
                    throw ParseError(message: "括号未闭合")
                }
                index += 1
                return val
            }
            return try parseNumber()
        }

        mutating func parseNumber() throws -> Double {
            skipWhitespace()
            let start = index
            var sawDigit = false
            var sawDot = false
            while !isAtEnd {
                let c = chars[index]
                if c.isASCII && c.isNumber {
                    sawDigit = true
                    index += 1
                } else if c == "." && !sawDot {
                    sawDot = true
                    index += 1
                } else {
                    break
                }
            }
            guard sawDigit else {
                throw ParseError(message: "请输入有效数字")
            }
            let token = String(chars[start..<index])
            guard let value = Double(token), value.isFinite else {
                throw ParseError(message: "数值格式无效")
            }
            return value
        }
    }
}
