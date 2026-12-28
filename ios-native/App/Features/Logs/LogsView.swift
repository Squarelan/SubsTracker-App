import SwiftUI
import UIKit
import SubsTrackerCore

/// L01: In-memory Logs Center with segmented Notification / Scheduler views,
/// cursor pagination, filtering, expandable details, and mandatory secret/URL redaction.
struct LogsView: View {
    @ObservedObject var logsStore: LogsStore
    @ObservedObject var bootstrapStore: BootstrapStore
    let stamp: SessionStamp?
    let coordinator: SessionCoordinator

    @State private var segment: Int = 0 // 0 = 通知日志, 1 = 调度日志
    @State private var expandedNotifyKeys: Set<String> = []
    @State private var expandedSchedulerKeys: Set<String> = []
    @State private var showingFilterSheet = false
    @State private var copyToast: String?

    var body: some View {
        let content = VStack(spacing: 0) {
            Picker("日志类型", selection: $segment) {
                Text("通知日志").tag(0)
                Text("调度日志").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .accessibilityIdentifier("logs_segment_picker")

            if let copyToast {
                StatusBanner(icon: "doc.on.doc.fill", text: copyToast, tint: .green)
                    .padding(.horizontal)
                    .padding(.bottom, 6)
            }

            if segment == 0 {
                notifyList
            } else {
                schedulerList
            }
        }
        .navigationTitle("日志")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if segment == 0 {
                    Button {
                        showingFilterSheet = true
                    } label: {
                        Image(systemName: logsStore.filter.isEmpty ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .accessibilityLabel("筛选通知日志")
                    .accessibilityIdentifier("logs_filter_button")
                }
                Button(action: refreshActive) {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("刷新日志")
                .accessibilityIdentifier("logs_refresh_button")
            }
        }
        .sheet(isPresented: $showingFilterSheet) {
            NotifyLogFilterSheet(
                initialFilter: logsStore.filter,
                subscriptions: bootstrapStore.data?.subscriptions ?? [],
                onApply: { next in
                    expandedNotifyKeys.removeAll()
                    logsStore.applyFilter(next, coordinator: coordinator)
                }
            )
        }
        .task(id: "\(stamp?.serverID ?? ""):\(stamp?.epoch ?? 0)") {
            if logsStore.notifyLogs.isEmpty && !logsStore.isLoadingNotify {
                logsStore.reloadNotifyLogs(coordinator: coordinator)
            }
            if logsStore.schedulerLogs.isEmpty && !logsStore.isLoadingScheduler {
                logsStore.refreshSchedulerLogs(coordinator: coordinator)
            }
        }

        if #available(iOS 16.0, *) {
            NavigationStack { content }
        } else {
            NavigationView { content }.navigationViewStyle(.stack)
        }
    }

    @ViewBuilder
    private var notifyList: some View {
        if logsStore.isLoadingNotify && logsStore.notifyLogs.isEmpty {
            ProgressView("正在加载通知日志…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = logsStore.notifyError, logsStore.notifyLogs.isEmpty {
            EmptyStateView(
                systemImage: "exclamationmark.triangle",
                title: "加载通知日志失败",
                description: err,
                actionTitle: "重试",
                action: { logsStore.reloadNotifyLogs(coordinator: coordinator) }
            )
        } else if logsStore.notifyLogs.isEmpty {
            EmptyStateView(
                systemImage: "tray",
                title: logsStore.filter.isEmpty ? "暂无通知日志" : "没有匹配的通知日志",
                description: logsStore.filter.isEmpty ? "触发提醒后将在此展示发送记录。" : "请调整或清空筛选条件。",
                actionTitle: logsStore.filter.isEmpty ? "刷新" : "清空筛选",
                action: {
                    if logsStore.filter.isEmpty {
                        logsStore.reloadNotifyLogs(coordinator: coordinator)
                    } else {
                        logsStore.applyFilter(.init(), coordinator: coordinator)
                    }
                }
            )
        } else {
            List {
                if !logsStore.filter.isEmpty {
                    Section {
                        HStack {
                            Text("已应用筛选：\(filterSummaryText())")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("清空") {
                                logsStore.applyFilter(.init(), coordinator: coordinator)
                            }
                            .font(.caption.weight(.semibold))
                        }
                    }
                }

                Section {
                    ForEach(logsStore.notifyLogs) { entry in
                        notifyRow(entry)
                    }
                }

                if let appendErr = logsStore.notifyAppendError {
                    Section {
                        StatusBanner(
                            icon: "exclamationmark.triangle",
                            text: "加载更多失败（已保留现有记录）：\(appendErr)",
                            tint: .orange,
                            actionTitle: "重试",
                            action: { logsStore.loadMoreNotifyLogs(coordinator: coordinator) }
                        )
                    }
                }

                if logsStore.notifyHasMore {
                    Section {
                        Button {
                            logsStore.loadMoreNotifyLogs(coordinator: coordinator)
                        } label: {
                            HStack {
                                Spacer()
                                if logsStore.isAppendingNotify {
                                    ProgressView()
                                } else {
                                    Text("加载更多")
                                        .fontWeight(.semibold)
                                }
                                Spacer()
                            }
                        }
                        .disabled(logsStore.isAppendingNotify)
                        .accessibilityIdentifier("logs_load_more_button")
                    }
                } else {
                    Section {
                        Text(logsStore.notifyTruncated ? "已达服务端日志查询上限" : "已加载全部记录")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .refreshable {
                logsStore.reloadNotifyLogs(coordinator: coordinator)
            }
        }
    }

    @ViewBuilder
    private func notifyRow(_ entry: NotifyLogEntry) -> some View {
        let isExpanded = expandedNotifyKeys.contains(entry.key)
        VStack(alignment: .leading, spacing: 8) {
            Button {
                if isExpanded {
                    expandedNotifyKeys.remove(entry.key)
                } else {
                    expandedNotifyKeys.insert(entry.key)
                }
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: entry.isSuccess ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(entry.isSuccess ? .green : .red)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(entry.title.map { LogRedactor.redact($0) } ?? entry.channel)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer()
                            Text(entry.isSuccess ? "成功" : "失败")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(entry.isSuccess ? .green : .red)
                        }
                        Text("\(entry.channel) · \(String(entry.timestamp.prefix(19)).replacingOccurrences(of: "T", with: " "))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("notify_log_row_\(entry.key)")

            if isExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    if let content = entry.content, !content.isEmpty {
                        Text(LogRedactor.redact(content))
                            .font(.caption)
                            .foregroundStyle(.primary)
                    }
                    if let error = entry.error, !error.isEmpty {
                        Text("错误：\(LogRedactor.redact(error))")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    if let raw = entry.rawSummary, !raw.isEmpty {
                        Text(LogRedactor.redact(raw))
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        UIPasteboard.general.string = entry.redactedSummaryText()
                        copyToast = "已复制脱敏摘要"
                    } label: {
                        Label("复制脱敏摘要", systemImage: "doc.on.doc")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("logs_copy_redacted_\(entry.key)")
                }
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var schedulerList: some View {
        if logsStore.isLoadingScheduler && logsStore.schedulerLogs.isEmpty {
            ProgressView("正在加载调度日志…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let err = logsStore.schedulerError, logsStore.schedulerLogs.isEmpty {
            EmptyStateView(
                systemImage: "exclamationmark.triangle",
                title: "加载调度日志失败",
                description: err,
                actionTitle: "重试",
                action: { logsStore.refreshSchedulerLogs(coordinator: coordinator) }
            )
        } else if logsStore.schedulerLogs.isEmpty {
            EmptyStateView(
                systemImage: "clock.badge.questionmark",
                title: "暂无调度日志",
                description: "服务端定时任务执行后将在此展示摘要。",
                actionTitle: "刷新",
                action: { logsStore.refreshSchedulerLogs(coordinator: coordinator) }
            )
        } else {
            List {
                ForEach(logsStore.schedulerLogs) { entry in
                    let isExpanded = expandedSchedulerKeys.contains(entry.key)
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            if isExpanded {
                                expandedSchedulerKeys.remove(entry.key)
                            } else {
                                expandedSchedulerKeys.insert(entry.key)
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(String(entry.startedAt.prefix(19)).replacingOccurrences(of: "T", with: " "))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .monospacedDigit()
                                    Text("检查 \(entry.checkedCount) · 命中 \(entry.matchedCount) · 发送 \(entry.sentCount)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                                Spacer()
                                Text(schedulerStatusText(entry.status))
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(schedulerStatusColor(entry.status))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if isExpanded {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("时区：\(entry.timezone)\(entry.currentHour.isEmpty ? "" : " · 时段 \(entry.currentHour)")")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text("去重 \(entry.dedupedCount) · 自动续订 \(entry.autoRenewedCount)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let reason = entry.reason, !reason.isEmpty {
                                    Text("原因：\(LogRedactor.redact(reason))")
                                        .font(.caption)
                                        .foregroundStyle(.primary)
                                }
                            }
                            .padding(.top, 2)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .listStyle(.insetGrouped)
            .refreshable {
                logsStore.refreshSchedulerLogs(coordinator: coordinator)
            }
        }
    }

    private func refreshActive() {
        if segment == 0 {
            logsStore.reloadNotifyLogs(coordinator: coordinator)
        } else {
            logsStore.refreshSchedulerLogs(coordinator: coordinator)
        }
    }

    private func filterSummaryText() -> String {
        var parts: [String] = []
        if let st = logsStore.filter.status, !st.isEmpty {
            parts.append(st == "success" ? "成功" : "失败")
        }
        if let ch = logsStore.filter.channel, !ch.isEmpty {
            parts.append(ch)
        }
        if let sid = logsStore.filter.subID, !sid.isEmpty {
            let name = bootstrapStore.data?.subscriptions.first(where: { $0.id == sid })?.name ?? sid
            parts.append(name)
        }
        return parts.joined(separator: " · ")
    }

    private func schedulerStatusText(_ s: String) -> String {
        switch s.lowercased() {
        case "ok": return "正常"
        case "partial": return "部分失败"
        case "skipped": return "已跳过"
        case "error": return "异常"
        default: return s
        }
    }

    private func schedulerStatusColor(_ s: String) -> Color {
        switch s.lowercased() {
        case "ok": return .green
        case "partial": return .orange
        case "error": return .red
        default: return .secondary
        }
    }
}

private struct NotifyLogFilterSheet: View {
    @Environment(\.dismiss) private var dismiss

    let subscriptions: [Subscription]
    let onApply: (NotifyLogFilter) -> Void

    @State private var status: String
    @State private var channel: String
    @State private var subID: String

    private let channels = ["telegram", "notifyx", "webhook", "wechatbot", "email", "bark", "gotify", "pushdeer", "wecom", "resend", "discord"]

    init(initialFilter: NotifyLogFilter, subscriptions: [Subscription], onApply: @escaping (NotifyLogFilter) -> Void) {
        self.subscriptions = subscriptions
        self.onApply = onApply
        self._status = State(initialValue: initialFilter.status ?? "")
        self._channel = State(initialValue: initialFilter.channel ?? "")
        self._subID = State(initialValue: initialFilter.subID ?? "")
    }

    var body: some View {
        let form = Form {
            Section("发送状态") {
                Picker("状态", selection: $status) {
                    Text("全部").tag("")
                    Text("成功").tag("success")
                    Text("失败").tag("failed")
                }
                .pickerStyle(.segmented)
            }

            Section("筛选维度") {
                Picker("通知渠道", selection: $channel) {
                    Text("全部渠道").tag("")
                    ForEach(channels, id: \.self) { ch in
                        Text(ch).tag(ch)
                    }
                }
                Picker("订阅项目", selection: $subID) {
                    Text("全部订阅").tag("")
                    ForEach(subscriptions) { sub in
                        Text(sub.name).tag(sub.id)
                    }
                }
            }

            Section {
                Button("重置筛选条件") {
                    status = ""
                    channel = ""
                    subID = ""
                }
            }
        }
        .navigationTitle("筛选通知日志")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("取消") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("应用") {
                    onApply(NotifyLogFilter(
                        subID: subID.isEmpty ? nil : subID,
                        channel: channel.isEmpty ? nil : channel,
                        status: status.isEmpty ? nil : status
                    ))
                    dismiss()
                }
                .font(.body.weight(.semibold))
                .accessibilityIdentifier("logs_filter_apply_button")
            }
        }

        if #available(iOS 16.0, *) {
            NavigationStack { form }
        } else {
            NavigationView { form }.navigationViewStyle(.stack)
        }
    }
}
