import SwiftUI
import SubsTrackerCore

/// S09: Edit or delete an individual payment record by `(subID, paymentID)`.
/// Never computes rolled-back expiry locally — reloads detail & bootstrap from server.
struct PaymentEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics

    let subscriptionID: String
    var subscriptionName: String? = nil
    let payment: PaymentRecord
    let stamp: SessionStamp?
    let coordinator: SessionCoordinator
    let onChanged: () -> Void

    @State private var dateString: String
    @State private var amountText: String
    @State private var currency: String
    @State private var note: String
    @State private var isBusy = false
    @State private var errorMessage: String?
    @State private var tool: PaymentTool?
    @State private var confirmDelete = false

    init(
        subscriptionID: String,
        subscriptionName: String? = nil,
        payment: PaymentRecord,
        timezone: String,
        stamp: SessionStamp?,
        coordinator: SessionCoordinator,
        onChanged: @escaping () -> Void
    ) {
        self.subscriptionID = subscriptionID
        self.subscriptionName = subscriptionName
        self.payment = payment
        self.stamp = stamp
        self.coordinator = coordinator
        self.onChanged = onChanged
        self._dateString = State(initialValue: CalendarDay.displayDate(payment.date, timezone: timezone))
        self._amountText = State(initialValue: String(format: "%.2f", payment.amount))
        self._currency = State(initialValue: payment.currency)
        self._note = State(initialValue: payment.note)
    }

    var body: some View {
        let form = Form {
            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section("付款详情") {
                if let subscriptionName, !subscriptionName.isEmpty {
                    HStack {
                        Text("所属订阅")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(subscriptionName)
                            .fontWeight(.semibold)
                            .accessibilityIdentifier("payment_target_name")
                    }
                }
                Button {
                    tool = .date
                } label: {
                    HStack {
                        Text("付款日期")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(dateString)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
            }

            AmountInputSection(
                amountText: $amountText,
                currency: $currency,
                title: "金额",
                allowEmpty: false,
                openKeypad: { tool = .calculator }
            )

            Section("备注") {
                TextField("备注（可选）", text: $note)
                    .accessibilityIdentifier("payment_note_field")
            }

            Section {
                Button("删除此付款记录", role: .destructive) {
                    confirmDelete = true
                }
                .disabled(isBusy)
                .accessibilityIdentifier("payment_delete_button")
            } footer: {
                Text("删除或修改后将从服务端重新加载详情与到期日。")
            }
        }
        .navigationTitle("编辑付款记录")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(isBusy)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: {
                    ActionGlyph(symbol: "xmark")
                }
                .accessibilityLabel("取消")
                    .disabled(isBusy)
                    .keyboardShortcut(.cancelAction)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    save()
                } label: {
                    ActionGlyph(symbol: "checkmark", prominent: true)
                }
                .accessibilityLabel("保存")
                .disabled(isBusy)
                .font(.body.weight(.semibold))
                .accessibilityIdentifier("payment_save_button")
                .keyboardShortcut("s", modifiers: .command)
                .nativeAction(prominent: true)
            }
        }
        .alert(
            "删除付款记录？",
            isPresented: $confirmDelete
        ) {
            Button("取消", role: .cancel) {}
            Button(
                "删除 \(CurrencyFormat.format(payment.amount, currency: payment.currency))（\(dateString)）",
                role: .destructive
            ) {
                deleteRecord()
            }
            .accessibilityIdentifier("payment_delete_confirm_button")
        } message: {
            Text("删除后将重新同步订阅详情，不自行推算到期日。")
        }

        let adaptiveForm = form
            .centeredAdaptiveMaxWidth(layoutMetrics.editorFormMaxWidth)
            .background(Color(.systemGroupedBackground))

        NavigationStack { adaptiveForm }
            .sheet(item: $tool) { selection in
                switch selection {
                case .calculator:
                    MathKeypadSheet(initialExpression: amountText, currency: currency) { amountText = $0 }
                case .date:
                    DualCalendarSheet(title: "选择付款日期", dateString: $dateString, preferLunar: false)
                }
            }
    }

    private func save() {
        guard !isBusy else { return }
        let eval = ExprParser.evaluate(amountText)
        guard eval.ok, let amount = eval.value, amount >= 0 else {
            errorMessage = eval.error ?? "金额不能为负数"
            return
        }
        guard SolarDate.parse(dateString) != nil else {
            errorMessage = "付款日期格式无效"
            return
        }
        isBusy = true
        errorMessage = nil
        let payload = PaymentUpdatePayload(
            date: dateString,
            amount: amount,
            currency: currency,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        Task {
            guard let stamp,
                  await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                isBusy = false
                errorMessage = "当前会话已失效，请重新登录"
                return
            }
            do {
                try await SubscriptionRepository(client: client).updatePayment(
                    subID: subscriptionID,
                    paymentID: payment.id,
                    payload: payload
                )
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                onChanged()
                dismiss()
            } catch let apiError as APIError where apiError.statusCode == 404 {
                isBusy = false
                errorMessage = "该付款记录已不存在，请关闭后刷新详情"
            } catch {
                isBusy = false
                errorMessage = error.localizedDescription
            }
        }
    }

    private func deleteRecord() {
        guard !isBusy else { return }
        isBusy = true
        errorMessage = nil
        Task {
            guard let stamp,
                  await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                isBusy = false
                errorMessage = "当前会话已失效，请重新登录"
                return
            }
            do {
                try await SubscriptionRepository(client: client).deletePayment(
                    subID: subscriptionID,
                    paymentID: payment.id
                )
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                onChanged()
                dismiss()
            } catch let apiError as APIError where apiError.statusCode == 404 {
                isBusy = false
                errorMessage = "该付款记录已不存在，请关闭后刷新详情"
            } catch {
                isBusy = false
                errorMessage = error.localizedDescription
            }
        }
    }
}
