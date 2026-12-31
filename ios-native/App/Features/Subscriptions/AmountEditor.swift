import SwiftUI
import SubsTrackerCore

/// S06: Reusable amount + currency + math expression preview + custom math keypad sheet.
struct AmountInputSection: View {
    @Binding var amountText: String
    @Binding var currency: String
    var title: String = "金额与币种"
    var allowEmpty: Bool = true
    let openKeypad: () -> Void

    private static let supportedCurrencies = ["CNY", "USD", "HKD", "TWD", "JPY", "EUR", "GBP", "KRW", "TRY"]

    private var preview: ExprResult? {
        let trimmed = amountText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return ExprParser.evaluate(trimmed)
    }

    private func shouldShowPreview(_ preview: ExprResult) -> Bool {
        if !preview.ok { return true }
        if let v = preview.value, v < 0 { return true }
        return amountText.contains(where: { "+-*/×÷()".contains($0) })
    }

    var body: some View {
        Section {
            Picker("币种", selection: $currency) {
                ForEach(Self.supportedCurrencies, id: \.self) { code in
                    Text("\(CurrencyFormat.symbol(for: code)) \(code)").tag(code)
                }
            }
            .accessibilityIdentifier("editor_currency_picker")

            HStack(spacing: 8) {
                Text(CurrencyFormat.symbol(for: currency))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 24, alignment: .leading)
                TextField(allowEmpty ? "留空为未定价，支持算式如 12+8" : "支持算式如 12+8", text: $amountText)
                    .keyboardType(.decimalPad)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("editor_amount_field")
                Button {
                    openKeypad()
                } label: {
                    ActionGlyph(symbol: "plus.forwardslash.minus")
                }
                .nativeAction()
                .buttonBorderShape(.circle)
                .frame(minWidth: 44, minHeight: 44)
                .accessibilityLabel("打开算式键盘")
                .accessibilityIdentifier("editor_math_keypad_button")
            }

            if let preview, shouldShowPreview(preview) {
                HStack {
                    if preview.ok, let val = preview.value, let formatted = preview.formatted {
                        if val < 0 {
                            Label("金额不能为负数", systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote)
                                .foregroundStyle(.red)
                        } else {
                            Text("算式结果：\(CurrencyFormat.symbol(for: currency))\(formatted)")
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(.green)
                                .monospacedDigit()
                            Spacer()
                            if amountText.trimmingCharacters(in: .whitespacesAndNewlines) != formatted {
                                Button("填入结果") {
                                    amountText = formatted
                                }
                                .font(.footnote.weight(.semibold))
                            }
                        }
                    } else if let err = preview.error {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
        } header: {
            Text(title)
        } footer: {
            if allowEmpty {
                Text("留空表示未定价。可用右侧计算器输入算式。")
            }
        }
    }
}

// The stable editor owns presentation, even when Form recycles an input row.
enum PaymentTool: String, Identifiable {
    case calculator, date
    var id: String { rawValue }
}

struct MathKeypadSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var expression: String
    let currency: String
    let onApply: (String) -> Void

    init(initialExpression: String, currency: String, onApply: @escaping (String) -> Void) {
        self._expression = State(initialValue: initialExpression)
        self.currency = currency
        self.onApply = onApply
    }

    private var evaluation: ExprResult? {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return ExprParser.evaluate(trimmed)
    }

    private var canApply: Bool {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }
        guard let res = evaluation, res.ok, let val = res.value else { return false }
        return val >= 0
    }

    private let rows: [[String]] = [
        ["(", ")", "C", "⌫"],
        ["7", "8", "9", "÷"],
        ["4", "5", "6", "×"],
        ["1", "2", "3", "-"],
        ["0", ".", "=", "+"],
    ]

    var body: some View {
        let content = ScrollView {
            keypad
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("算式键盘")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: {
                    ActionGlyph(symbol: "xmark")
                }
                .accessibilityLabel("取消")
                    .accessibilityIdentifier("math_keypad_cancel_button")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.isEmpty {
                        onApply("")
                    } else if let eval = evaluation, eval.ok, let formatted = eval.formatted {
                        onApply(formatted)
                    }
                    dismiss()
                } label: {
                    ActionGlyph(symbol: "checkmark", prominent: true)
                }
                .accessibilityLabel("完成")
                .disabled(!canApply)
                .font(.body.weight(.semibold))
                .accessibilityIdentifier("math_keypad_done_button")
                .nativeAction(prominent: true)
            }
        }

        NavigationStack { content }
    }

    private var keypad: some View {
        VStack(spacing: 16) {
            VStack(alignment: .trailing, spacing: 6) {
                Text(expression.isEmpty ? "0" : expression)
                    .font(.system(size: 32, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                    .accessibilityIdentifier("math_keypad_display")

                if let eval = evaluation {
                    if eval.ok, let val = eval.value, let formatted = eval.formatted {
                        Text(val < 0 ? "金额不能为负数" : "= \(CurrencyFormat.symbol(for: currency))\(formatted)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(val < 0 ? .red : .secondary)
                            .monospacedDigit()
                    } else if let err = eval.error {
                        Text(err)
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                } else {
                    Text("留空表示未定价")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))

            VStack(spacing: 10) {
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: 10) {
                        ForEach(row, id: \.self) { key in
                            Button {
                                handleKey(key)
                            } label: {
                                Group {
                                    if key == "⌫" {
                                        Image(systemName: "delete.backward").fontWeight(.bold)
                                    } else {
                                        Text(key).monospacedDigit()
                                    }
                                }
                                .font(.title3.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 38)
                                .foregroundStyle(buttonForeground(for: key))
                            }
                            .nativeAction(prominent: key == "=")
                            .buttonBorderShape(.capsule)
                            .accessibilityLabel(key == "⌫" ? "退格" : key == "C" ? "清空" : key)
                            .accessibilityIdentifier("keypad_key_\(key)")
                        }
                    }
                }
            }

        }
        .padding()
    }

    private func handleKey(_ key: String) {
        switch key {
        case "C":
            expression = ""
        case "⌫":
            if !expression.isEmpty { expression.removeLast() }
        case "=":
            if let eval = evaluation, eval.ok, let formatted = eval.formatted {
                expression = formatted
            }
        default:
            expression.append(key)
        }
    }

    private func buttonForeground(for key: String) -> Color {
        if key == "=" { return .white }
        if ["÷", "×", "-", "+", "="].contains(key) {
            return .accentColor
        }
        return .primary
    }
}
