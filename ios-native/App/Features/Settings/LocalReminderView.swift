import SwiftUI
import UIKit
import SubsTrackerCore
import SubsTrackerShared

/// T08: Native iOS local notification & WidgetKit sync settings view.
/// Requests notification permission ONLY when the user turns on the toggle; hides Android-only options.
struct LocalReminderView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics
    @ObservedObject var deps: AppDependencies
    @ObservedObject var bootstrapStore: BootstrapStore
    let activeProfile: ServerProfile?
    let stamp: SessionStamp?

    @State private var authStatus: NotificationAuthStatus = .notDetermined
    @State private var isEnabled: Bool = false
    @State private var summary: ReconcileSummary?
    @State private var isBusy = false
    @State private var feedbackText: String?
    @State private var feedbackIsError = false
    @State private var widgetSyncText: String = ""

    var body: some View {
        Form {
            if let feedbackText {
                Section {
                    Label(feedbackText, systemImage: feedbackIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(feedbackIsError ? .red : .green)
                }
            }

            Section {
                HStack {
                    Text("系统权限状态")
                    Spacer()
                    Text(authStatus.displayLabel)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(authStatus.isGranted ? .green : (authStatus == .denied ? .red : .secondary))
                        .accessibilityIdentifier("local_notify_auth_status")
                }

                if authStatus == .denied {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        Label("前往系统设置开启通知", systemImage: "arrow.up.forward.app")
                    }
                }

                Toggle("启用本机到期提醒", isOn: Binding(
                    get: { isEnabled },
                    set: { next in
                        toggleEnabled(next)
                    }
                ))
                .disabled(isBusy)
                .accessibilityIdentifier("local_notify_enable_toggle")

                Button {
                    rescheduleNow()
                } label: {
                    Label("立即重新排程", systemImage: "arrow.clockwise")
                }
                .disabled(isBusy || !isEnabled)
                .accessibilityIdentifier("local_notify_reschedule_button")

                Button {
                    sendTest()
                } label: {
                    Label("发送测试通知", systemImage: "bell.badge")
                }
                .disabled(isBusy || !authStatus.isGranted)
                .accessibilityIdentifier("local_notify_test_button")
            } header: {
                Text("本地通知")
            } footer: {
                Text("仅在您手动开启时请求通知权限。iOS 系统最多保留 60 条待发提醒，后台续排受系统省电策略调度，打开应用时会自动补齐。")
            }

            Section {
                if let summary {
                    HStack {
                        Text("排程状态")
                        Spacer()
                        Text(summary.statusDescription)
                            .font(.caption)
                            .foregroundStyle(summary.isPartialFailure ? .orange : .secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    HStack {
                        Text("计划总数")
                        Spacer()
                        Text("共 \(summary.totalPlanned) 条（上限 60 条）")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .accessibilityIdentifier("local_notify_total_count")
                    }

                    if summary.previewItems.isEmpty {
                        Text("当前没有待发提醒预览")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(summary.previewItems) { item in
                            VStack(alignment: .leading, spacing: 3) {
                                if layoutMetrics.isAccessibilityCategory {
                                    Text(item.title)
                                        .font(.subheadline.weight(.semibold))
                                        .fixedSize(horizontal: false, vertical: true)
                                    Text(formatReminderTime(item.scheduledAtUTC))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                } else {
                                    HStack(alignment: .top, spacing: 8) {
                                        Text(item.title)
                                            .font(.subheadline.weight(.semibold))
                                            .fixedSize(horizontal: false, vertical: true)
                                        Spacer(minLength: 4)
                                        Text(formatReminderTime(item.scheduledAtUTC))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                }
                                Text(item.body)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } else {
                    Text("尚未生成排程预览")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("即将发送预览（前 10 条）")
            }

            Section {
                HStack {
                    Text("后台续排")
                    Spacer()
                    Text(backgroundStatusText)
                        .font(.caption)
                        .foregroundStyle(deps.backgroundRefreshManager.lastSubmitError != nil ? .orange : .secondary)
                        .multilineTextAlignment(.trailing)
                }
                HStack {
                    Text("桌面小组件")
                    Spacer()
                    Text(deps.widgetWriter.isAppGroupAvailable ? "可用" : "未配置 App Group")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(deps.widgetWriter.isAppGroupAvailable ? .green : .orange)
                }

                if !deps.widgetWriter.isAppGroupAvailable {
                    Text("当前构建未启用共享容器权限，桌面小组件暂不可同步数据。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("隐私脱敏")
                    Spacer()
                    Text(deps.biometricLockEnabled ? "应用锁开启时隐藏敏感信息" : "正常显示")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !widgetSyncText.isEmpty {
                    HStack {
                        Text("最近同步")
                        Spacer()
                        Text(widgetSyncText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }

                Button {
                    syncWidgetNow()
                } label: {
                    Label("立即同步小组件", systemImage: "rectangle.stack.badge.plus")
                }
                .disabled(isBusy || bootstrapStore.data == nil)
                .accessibilityIdentifier("widget_sync_button")
            } header: {
                Text("桌面小组件")
            }
        }
        .centeredAdaptiveMaxWidth(layoutMetrics.editorFormMaxWidth)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("本地通知与小组件")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await refreshStatus()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await refreshStatus() }
            }
        }
    }

    private var backgroundStatusText: String {
        if let regErr = deps.backgroundRefreshManager.lastRegistrationError {
            return regErr
        }
        if let subErr = deps.backgroundRefreshManager.lastSubmitError {
            return subErr
        }
        if let accepted = deps.backgroundRefreshManager.lastAcceptedEarliestDate {
            return "系统已接受续排请求（最早 \(CalendarDay.formatShortTime(accepted))，实际唤醒由系统决定）"
        }
        return isEnabled ? "待提交" : "已暂停"
    }

    private func refreshStatus() async {
        authStatus = await deps.notificationReconciler.authorizationStatus()
        isEnabled = await deps.notificationReconciler.isEnabled
        if let data = bootstrapStore.data {
            summary = await deps.notificationReconciler.reconcile(
                bootstrap: data,
                serverID: activeProfile?.id,
                now: deps.nowProvider(),
                urlScheme: AppIdentity.current.urlScheme,
                epoch: stamp?.epoch
            )
        } else {
            summary = await deps.notificationReconciler.currentSummary()
        }
        updateWidgetSyncText()
    }

    private func toggleEnabled(_ next: Bool) {
        guard !isBusy else { return }
        isBusy = true
        feedbackText = nil
        Task {
            let result = await deps.notificationReconciler.setEnabled(next)
            authStatus = await deps.notificationReconciler.authorizationStatus()
            isEnabled = result
            if next && !result {
                deps.cancelBackgroundRefresh()
                feedbackText = "未能获取系统通知权限，请在系统设置中手动允许。"
                feedbackIsError = true
            } else if result, let data = bootstrapStore.data {
                let res = await deps.notificationReconciler.reconcile(
                    bootstrap: data,
                    serverID: activeProfile?.id,
                    now: deps.nowProvider(),
                    urlScheme: AppIdentity.current.urlScheme,
                    epoch: stamp?.epoch
                )
                await deps.scheduleBackgroundRefreshIfEligible()
                summary = res
                feedbackText = res.statusDescription
                feedbackIsError = res.isPartialFailure
            } else {
                deps.cancelBackgroundRefresh()
                feedbackText = "已关闭本机到期提醒"
                feedbackIsError = false
                summary = await deps.notificationReconciler.currentSummary()
            }
            isBusy = false
        }
    }

    private func rescheduleNow() {
        guard !isBusy, let data = bootstrapStore.data else { return }
        isBusy = true
        feedbackText = nil
        Task {
            let res = await deps.notificationReconciler.reconcile(
                bootstrap: data,
                serverID: activeProfile?.id,
                now: deps.nowProvider(),
                urlScheme: AppIdentity.current.urlScheme,
                epoch: stamp?.epoch
            )
            await deps.scheduleBackgroundRefreshIfEligible()
            summary = res
            feedbackText = res.statusDescription
            feedbackIsError = res.isPartialFailure
            isBusy = false
        }
    }

    private func sendTest() {
        guard !isBusy else { return }
        isBusy = true
        feedbackText = nil
        Task {
            do {
                try await deps.notificationReconciler.sendTestNotification(
                    urlScheme: AppIdentity.current.urlScheme,
                    serverID: activeProfile?.id
                )
                feedbackText = "已发送测试通知，将在约 2 秒后弹出。"
                feedbackIsError = false
            } catch {
                feedbackText = error.localizedDescription
                feedbackIsError = true
            }
            isBusy = false
        }
    }

    private func syncWidgetNow() {
        guard let data = bootstrapStore.data else { return }
        let ok = deps.widgetWriter.sync(
            bootstrap: data,
            now: deps.nowProvider(),
            serverID: activeProfile?.id,
            serverName: activeProfile?.name,
            isLocked: deps.biometricLockEnabled,
            urlScheme: AppIdentity.current.urlScheme
        )
        updateWidgetSyncText()
        if ok {
            feedbackText = "已同步桌面小组件数据（\(deps.widgetWriter.lastItemCount) 条）"
            feedbackIsError = false
        } else {
            feedbackText = "当前构建未配置 App Group，无法写入小组件快照。"
            feedbackIsError = true
        }
    }

    private func updateWidgetSyncText() {
        if let date = deps.widgetWriter.lastSyncDate {
            let suffix = deps.widgetWriter.lastWasRedacted ? "（已脱敏）" : ""
            widgetSyncText = "\(CalendarDay.formatShortTime(date)) · \(deps.widgetWriter.lastItemCount) 条\(suffix)"
        } else {
            widgetSyncText = ""
        }
    }

    private func formatReminderTime(_ date: Date) -> String {
        let tz = bootstrapStore.data?.timezone ?? "Asia/Shanghai"
        let calDay = CalendarDay.formatYYYYMMDD(date, timezone: tz)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = CalendarDay.resolveTimeZone(tz)
        let c = cal.dateComponents([.hour, .minute], from: date)
        return String(format: "%@ %02d:%02d", calDay, c.hour ?? 0, c.minute ?? 0)
    }
}
