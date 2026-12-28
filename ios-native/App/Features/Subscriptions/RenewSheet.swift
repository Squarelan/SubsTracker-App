import SwiftUI
import SubsTrackerCore

/// S08: Subscription renewal sheet with double-tap guard and unknown-outcome handling.
struct RenewSheet: View {
    @Environment(\.dismiss) private var dismiss

    let subscription: Subscription
    let timezone: String
    let stamp: SessionStamp?
    let coordinator: SessionCoordinator
    let nowProvider: @Sendable () -> Date
    let onRenewed: (Subscription) -> Void

    @State private var paymentDateString: String
    @State private var amountText: String
    @State private var currency: String
    @State private var periodMultiplier: Int = 1
    @State private var note: String = ""
    @State private var commitState: FormCommitState = .clean
    @State private var showingDatePicker = false

    init(
        subscription: Subscription,
        timezone: String,
        stamp: SessionStamp?,
        coordinator: SessionCoordinator,
        nowProvider: @escaping @Sendable () -> Date,
        onRenewed: @escaping (Subscription) -> Void
    ) {
        self.subscription = subscription
        self.timezone = timezone
        self.stamp = stamp
        self.coordinator = coordinator
        self.nowProvider = nowProvider
        self.onRenewed = onRenewed
        self._paymentDateString = State(initialValue: CalendarDay.formatYYYYMMDD(nowProvider(), timezone: timezone))
        self._amountText = State(initialValue: subscription.amount.map { String(format: "%.2f", $0) } ?? "")
        self._currency = State(initialValue: subscription.currency)
    }

    private var isSubmitting: Bool {
        if case .submitting = commitState { return true }
        return false
    }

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

    var body: some View {
        let form = Form {
            if case .failed(let msg) = commitState {
                Section {
                    Label(msg, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            } else if case .unknown(let msg) = commitState {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(msg, systemImage: "questionmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                        Button("关闭并刷新核对") {
                            onRenewed(subscription)
                            dismiss()
                        }
                        .font(.footnote.weight(.semibold))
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
                }

                Button {
                    showingDatePicker = true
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

            AmountInputSection(amountText: $amountText, currency: $currency, title: "本次付款金额")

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
                Button("取消") { dismiss() }
                    .disabled(isSubmitting)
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
                .disabled(isSubmitting)
                .accessibilityIdentifier("renew_confirm_button")
            }
        }
        .sheet(isPresented: $showingDatePicker) {
            DualCalendarSheet(title: "选择付款日期", dateString: $paymentDateString, preferLunar: subscription.useLunar)
        }

        if #available(iOS 16.0, *) {
            NavigationStack { form }
        } else {
            NavigationView { form }.navigationViewStyle(.stack)
        }
    }

    private func confirmRenew() {
        guard !isSubmitting else { return }
        var amountValue: Double?
        let trimmedAmount = amountText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedAmount.isEmpty {
            let eval = ExprParser.evaluate(trimmedAmount)
            guard eval.ok, let v = eval.value, v >= 0 else {
                commitState = .failed(eval.error ?? "金额不能为负数")
                return
            }
            amountValue = v
        }

        commitState = .submitting
        Task {
            guard let stamp,
                  await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                commitState = .failed("当前会话已失效，请重新登录")
                return
            }
            do {
                let updated = try await SubscriptionRepository(client: client).renew(
                    id: subscription.id,
                    paymentDate: paymentDateString,
                    amount: amountValue,
                    periodMultiplier: periodMultiplier,
                    note: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : note
                )
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                commitState = .committed
                onRenewed(updated)
                dismiss()
            } catch let apiError as APIError {
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                if apiError.isNetworkError {
                    commitState = .unknown("网络中断，无法确认续订是否成功。请勿重复提交，先关闭并刷新核对。")
                } else {
                    commitState = .failed(apiError.localizedDescription)
                }
            } catch {
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                commitState = .failed(error.localizedDescription)
            }
        }
    }
}
