import SwiftUI
import SubsTrackerCore

struct ScheduleView: View {
    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics
    let coordinator: SessionCoordinator
    @ObservedObject var bootstrapStore: BootstrapStore
    let initialConfig: SafeConfig
    let stamp: SessionStamp
    let nowProvider: @Sendable () -> Date
    let onConfigUpdated: (SafeConfig) -> Void
    let onSyncDeviceReminders: () async -> ReconcileSummary?

    @State private var timezone: String
    @State private var slots: [String]
    @State private var notifyEveryAllowedHour: Bool
    @State private var paymentHistoryLimit: Int
    @State private var debugLogs: Bool

    @State private var showingTimezonePicker = false
    @State private var draftHour = Date()
    @State private var isSaving = false
    @State private var feedback: String?
    @State private var errorMessage: String?

    init(
        coordinator: SessionCoordinator,
        bootstrapStore: BootstrapStore,
        initialConfig: SafeConfig,
        stamp: SessionStamp,
        nowProvider: @escaping @Sendable () -> Date,
        onConfigUpdated: @escaping (SafeConfig) -> Void,
        onSyncDeviceReminders: @escaping () async -> ReconcileSummary?
    ) {
        self.coordinator = coordinator
        self.bootstrapStore = bootstrapStore
        self.initialConfig = initialConfig
        self.stamp = stamp
        self.nowProvider = nowProvider
        self.onConfigUpdated = onConfigUpdated
        self.onSyncDeviceReminders = onSyncDeviceReminders
        _timezone = State(initialValue: initialConfig.timezone)
        _slots = State(initialValue: ScheduleNormalization.normalizeSlots(initialConfig.notificationHours))
        _notifyEveryAllowedHour = State(initialValue: initialConfig.notifyEveryAllowedHour)
        _paymentHistoryLimit = State(initialValue: ScheduleNormalization.clampPaymentHistoryLimit(initialConfig.paymentHistoryLimit))
        _debugLogs = State(initialValue: initialConfig.debugLogs)
    }

    private var previewSummary: String {
        ScheduleNormalization.previewText(
            timezone: timezone,
            slots: slots,
            everyAllowedHour: notifyEveryAllowedHour
        )
    }

    private var nextRunText: String? {
        guard let next = ScheduleNormalization.nextOccurrence(
            after: nowProvider(),
            timezone: timezone,
            slots: slots
        ), let tz = TimeZone(identifier: timezone) else { return nil }
        let df = DateFormatter()
        df.timeZone = tz
        df.dateFormat = "yyyy-MM-dd HH:mm"
        return "\(df.string(from: next))（\(timezone)）"
    }

    var body: some View {
        Form {
            if let feedback {
                Section {
                    Label(feedback, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
            }
            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section("时区") {
                Button {
                    showingTimezonePicker = true
                } label: {
                    HStack {
                        Text("IANA 时区")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text(timezone)
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .accessibilityIdentifier("schedule_timezone_button")
            }

            Section {
                if slots.isEmpty {
                    Text("暂未设置提醒时段")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(slots, id: \.self) { slot in
                        HStack {
                            Label(slot, systemImage: "clock")
                            Spacer()
                            Button("移除", role: .destructive) {
                                slots.removeAll { $0 == slot }
                            }
                            .font(.footnote)
                            .accessibilityIdentifier("schedule_remove_slot_\(slot)")
                        }
                    }
                }

                HStack {
                    DatePicker("添加时段", selection: $draftHour, displayedComponents: .hourAndMinute)
                    Button("添加") {
                        let comps = Calendar.current.dateComponents([.hour, .minute], from: draftHour)
                        let raw = String(format: "%02d:%02d", comps.hour ?? 9, comps.minute ?? 0)
                        if let next = ScheduleNormalization.addSlot(raw, to: slots) {
                            slots = next
                        }
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("schedule_add_slot_button")
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(["08:00", "09:00", "12:30", "18:00", "21:00"], id: \.self) { preset in
                            Button(preset) {
                                if let next = ScheduleNormalization.addSlot(preset, to: slots) {
                                    slots = next
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("允许通知时段（自动排序去重）")
            } footer: {
                Text("支持分钟级时段 HH:mm，自动兼容旧版整点配置。")
            }

            Section("调度策略与日志") {
                Toggle("允许时段内每次重复提醒", isOn: $notifyEveryAllowedHour)
                    .accessibilityIdentifier("schedule_repeat_toggle")

                Stepper(value: $paymentHistoryLimit, in: 10...1000, step: 10) {
                    HStack {
                        Text("支付历史保留上限")
                        Spacer()
                        Text("\(paymentHistoryLimit) 条")
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("schedule_history_limit_stepper")

                Toggle("启用调试日志", isOn: $debugLogs)
                    .accessibilityIdentifier("schedule_debug_logs_toggle")
            }

            Section("实时预览") {
                Text(previewSummary)
                    .font(.footnote)
                if let nextRunText {
                    LabeledRow(title: "下次命中", value: nextRunText)
                }
            }

            Section {
                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        Spacer()
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("保存并重排本地提醒")
                                .fontWeight(.semibold)
                        }
                        Spacer()
                    }
                }
                .disabled(isSaving)
                .accessibilityIdentifier("schedule_save_button")
            }
        }
        .centeredAdaptiveMaxWidth(layoutMetrics.editorFormMaxWidth)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("时区与通知时段")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingTimezonePicker) {
            TimezonePickerSheet(selectedTimezone: $timezone)
        }
    }

    private func save() async {
        errorMessage = nil
        feedback = nil
        guard await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            errorMessage = "会话已切换，请返回重试"
            return
        }
        let normalizedSlots = ScheduleNormalization.normalizeSlots(slots)
        slots = normalizedSlots
        let clampedLimit = ScheduleNormalization.clampPaymentHistoryLimit(paymentHistoryLimit)
        paymentHistoryLimit = clampedLimit
        let patch: [String: Any] = [
            "TIMEZONE": timezone,
            "NOTIFICATION_HOURS": normalizedSlots,
            "NOTIFY_EVERY_ALLOWED_HOUR": notifyEveryAllowedHour,
            "PAYMENT_HISTORY_LIMIT": clampedLimit,
            "DEBUG_LOGS": debugLogs
        ]
        isSaving = true
        defer { isSaving = false }
        do {
            let result = try await ConfigRepository(client: client).updateConfig(patch)
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            onConfigUpdated(result.config)
            _ = await onSyncDeviceReminders()
            feedback = "已保存时区与时段配置，并已更新本地提醒排程"
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            errorMessage = error.localizedDescription
        }
    }
}

private struct TimezonePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedTimezone: String
    @State private var query = ""

    private let allZones = ScheduleNormalization.allTimezones()

    private var filteredZones: [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return allZones }
        return allZones.filter { $0.lowercased().contains(trimmed) }
    }

    @ViewBuilder
    var body: some View {
        if #available(iOS 16.0, *) {
            NavigationStack { timezoneList }
        } else {
            NavigationView { timezoneList }.navigationViewStyle(.stack)
        }
    }

    private var timezoneList: some View {
        List(filteredZones, id: \.self) { zone in
            Button {
                selectedTimezone = zone
                dismiss()
            } label: {
                HStack {
                    Text(zone)
                        .foregroundStyle(.primary)
                    Spacer()
                    if zone == selectedTimezone {
                        Image(systemName: "checkmark")
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .searchable(text: $query, prompt: "搜索 IANA 时区")
        .navigationTitle("选择时区")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("关闭") { dismiss() }
            }
        }
    }
}
