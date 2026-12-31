import SwiftUI
import SubsTrackerCore

/// S08: Subscription renewal sheet backed by RenewSubmissionGuard.
/// Blocks duplicate submission on unknown network outcome, preserves draft, and provides active read-back verification.
struct RenewSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics

    let subscription: Subscription
    let timezone: String
    let stamp: SessionStamp?
    let coordinator: SessionCoordinator
    var unknownWriteTracker: PendingUnknownWriteTracker? = nil
    let nowProvider: @Sendable () -> Date
    let onRenewed: (Subscription) -> Void

    @State private var paymentDateString: String
    @State private var amountText: String
    @State private var currency: String
    @State private var periodMultiplier: Int = 1
    @State private var note: String = ""
    @State private var guardState: WriteOutcomeState = .idle
    @State private var guardHolder: RenewSubmissionGuard
    @State private var tool: PaymentTool?
    @State private var showingManualOverrideConfirm = false

    init(
        subscription: Subscription,
        timezone: String,
        stamp: SessionStamp?,
        coordinator: SessionCoordinator,
        unknownWriteTracker: PendingUnknownWriteTracker? = nil,
        nowProvider: @escaping @Sendable () -> Date,
        onRenewed: @escaping (Subscription) -> Void
    ) {
        self.subscription = subscription
        self.timezone = timezone
        self.stamp = stamp
        self.coordinator = coordinator
        self.unknownWriteTracker = unknownWriteTracker
        self.nowProvider = nowProvider
        self.onRenewed = onRenewed
        let initialGuard = RenewSubmissionGuard(
            subscription: subscription,
            stamp: stamp,
            tracker: unknownWriteTracker
        )
        self._guardHolder = State(initialValue: initialGuard)
        self._guardState = State(initialValue: initialGuard.state)
        self._paymentDateString = State(initialValue: CalendarDay.formatYYYYMMDD(nowProvider(), timezone: timezone))
        self._amountText = State(initialValue: subscription.amount.map { String(format: "%.2f", $0) } ?? "")
        self._currency = State(initialValue: subscription.currency)
    }

    private var isSubmitting: Bool { guardState.isSubmitting }
    private var isUnknownBlocked: Bool { guardState.isUnknownBlocked }
    private var confirmDisabled: Bool { !guardState.canSubmit }

    private var previewNextExpiry: String? {
        guard let exp = subscription.parsedExpiryDate else { return nil }
        let baseStr = CalendarDay.formatYYYYMMDD(exp, timezone: timezone)
        guard let solar = SolarDate.parse(baseStr) else { return nil }
        if subscription.useLunar, let lunar = LunarCalendar.solar2lunar(year: solar.year, month: solar.month, day: solar.day) {
            if let nextLunar = LunarCalendar.addLunarPeriod(lunar, value: subscription.periodValue * periodMultiplier, unit: subscription.periodUnit),
               let nextSolar = LunarCalendar.lunar2solar(year: nextLunar.year, month: nextLunar.month, day: nextLunar.day, isLeap: nextLunar.isLeap) {
                return "\(nextSolar.yyyyMMdd)（\(nextLunar.fullStr)）"
            }
            return nil
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let base = cal.date(from: DateComponents(year: solar.year, month: solar.month, day: solar.day)) else { return nil }
        let comp: Calendar.Component = subscription.periodUnit == "day" ? .day : (subscription.periodUnit == "year" ? .year : .month)
        guard let next = cal.date(byAdding: comp, value: subscription.periodValue * periodMultiplier, to: base) else { return nil }
        let c = cal.dateComponents([.year, .month, .day], from: next)
        guard let y = c.year, let m = c.month, let d = c.day else { return nil }
        return SolarDate(year: y, month: m, day: d).yyyyMMdd
    }

    @ViewBuilder
    var body: some View {
        if !subscription.canRenew {
            Text("该订阅模式不支持续订")
                .foregroundStyle(.secondary)
                .padding()
                .accessibilityIdentifier("renew_unsupported_label")
        } else {
            let content = renewForm
                .centeredAdaptiveMaxWidth(layoutMetrics.editorFormMaxWidth)
                .background(Color(.systemGroupedBackground))
            NavigationStack { content }
                .sheet(item: $tool) { selection in
                    switch selection {
                    case .calculator:
                        MathKeypadSheet(initialExpression: amountText, currency: currency) { amountText = $0 }
                    case .date:
                        DualCalendarSheet(title: "选择付款日期", dateString: $paymentDateString, preferLunar: subscription.useLunar)
                    }
                }
        }
    }

    private var renewForm: some View {
        Form {
            if case .failed(let msg) = guardState {
                Section {
                    Label(msg, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            } else if case .unknown(let info) = guardState {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(info.message, systemImage: "questionmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .accessibilityIdentifier("renew_unknown_banner")

                        if let detail = info.verificationMessage {
                            Text(detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 12) {
                            Button {
                                verifyReadBack()
                            } label: {
                                if info.isVerifying {
                                    ProgressView()
                                } else {
                                    Text("刷新核对")
                                        .fontWeight(.semibold)
                                }
                            }
                            .disabled(info.isVerifying)
                            .accessibilityIdentifier("renew_verify_button")

                            if info.requiresManualOverride {
                                Button("解锁重试", role: .destructive) {
                                    showingManualOverrideConfirm = true
                                }
                                .font(.footnote)
                                .disabled(info.isVerifying)
                                .accessibilityIdentifier("renew_manual_unlock_button")
                            }
                        }
                    }
                }
            }

            Section("续订信息") {
                HStack {
                    Text("订阅")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(subscription.name)
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("renew_target_name")
                }

                Button {
                    tool = .date
                } label: {
                    HStack {
                        Text("付款日期")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(paymentDateString)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }

                Stepper(value: $periodMultiplier, in: 1...24) {
                    HStack {
                        Text("续订周期数")
                        Spacer()
                        Text("× \(periodMultiplier)（\(subscription.periodLabel)）")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .accessibilityIdentifier("renew_multiplier_stepper")

                if let preview = previewNextExpiry {
                    HStack {
                        Text("预计新到期日")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(preview)
                            .foregroundStyle(.green)
                            .monospacedDigit()
                    }
                }
            }

            AmountInputSection(amountText: $amountText, currency: $currency, title: "本次付款金额", openKeypad: { tool = .calculator })

            Section {
                TextField("付款备注（可选）", text: $note)
                    .accessibilityIdentifier("renew_note_field")
            } header: {
                Text("备注")
            } footer: {
                Text("最终到期日与付款记录以服务端返回为准。")
            }
        }
        .navigationTitle("续订订阅")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(isSubmitting)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                SystemToolbarAction(.close, "关闭") { dismiss() }
                    .disabled(isSubmitting)
                    .keyboardShortcut(.cancelAction)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    confirmRenew()
                } label: {
                    if isSubmitting {
                        ProgressView()
                    } else {
                        Text("确认续订").fontWeight(.semibold)
                    }
                }
                .disabled(confirmDisabled)
                .accessibilityIdentifier("renew_confirm_button")
                .keyboardShortcut("s", modifiers: .command)
                .nativeAction(prominent: true)
            }
        }
        .alert("确认未重复续订并解锁重试？", isPresented: $showingManualOverrideConfirm) {
            Button("取消", role: .cancel) {}
            Button("我已核实，解锁重试", role: .destructive) {
                guardHolder.unlockRetryAfterManualConfirmation(stamp: stamp)
                guardState = guardHolder.state
            }
        } message: {
            Text("系统尚未确认上一笔续订是否已落库。请在确认服务端未新增付款后再解锁重试，避免重复扣费。")
        }
    }

    private func confirmRenew() {
        guard guardHolder.canSubmit else { return }
        var amountValue: Double?
        let trimmedAmount = amountText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAmount.isEmpty {
            let eval = ExprParser.evaluate(trimmedAmount)
            guard eval.ok, let v = eval.value, v >= 0 else {
                guardState = .failed(eval.error ?? "金额不能为负数")
                return
            }
            amountValue = v
        }

        guardState = .submitting
        Task {
            let outcome = await guardHolder.submit(
                stamp: stamp,
                coordinator: coordinator,
                paymentDate: paymentDateString,
                amount: amountValue,
                periodMultiplier: periodMultiplier,
                note: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
            )
            guardState = outcome
            if case .committed(let updated) = outcome {
                onRenewed(updated)
                dismiss()
            }
        }
    }

    private func verifyReadBack() {
        Task {
            let outcome = await guardHolder.verifyByReadBack(
                stamp: stamp,
                coordinator: coordinator
            )
            guardState = outcome
            if case .committed(let fetched) = outcome {
                onRenewed(fetched)
                dismiss()
            }
        }
    }
}
