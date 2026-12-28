import SwiftUI
import SubsTrackerCore

struct SubscriptionDetail: View {
    let subscriptionID: String
    let fallback: Subscription?
    let timezone: String
    let stamp: SessionStamp?
    let coordinator: SessionCoordinator
    let nowProvider: @Sendable () -> Date
    var onReturnToList: (() -> Void)?

    @StateObject private var store = SubscriptionStore()

    private var activeSub: Subscription? {
        store.subscription ?? fallback
    }

    var body: some View {
        Group {
            if store.isNotFound {
                EmptyStateView(
                    systemImage: "questionmark.folder",
                    title: "订阅不存在",
                    description: "该条目可能已被删除或不属于当前实例。",
                    actionTitle: onReturnToList != nil ? "返回列表" : "重新加载",
                    action: {
                        if let onReturnToList {
                            onReturnToList()
                        } else {
                            reload()
                        }
                    }
                )
            } else if let sub = activeSub {
                detailForm(sub)
            } else if store.isLoadingDetail {
                ProgressView("正在加载订阅详情…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let err = store.errorMessage {
                EmptyStateView(
                    systemImage: "wifi.exclamationmark",
                    title: "加载详情失败",
                    description: err,
                    actionTitle: "重试",
                    action: reload
                )
            } else {
                EmptyStateView(
                    systemImage: "doc.text.magnifyingglass",
                    title: "选择一项订阅",
                    description: "从左侧列表查看到期日、金额、提醒规则与付款记录。"
                )
            }
        }
        .navigationTitle(activeSub?.name ?? "订阅详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: reload) {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("刷新详情")
                .accessibilityIdentifier("detail_refresh_button")
            }
        }
        .task(id: "\(stamp?.serverID ?? ""):\(stamp?.epoch ?? 0):\(subscriptionID)") {
            reload()
        }
    }

    private func reload() {
        store.load(id: subscriptionID, fallback: fallback, stamp: stamp, coordinator: coordinator)
    }

    @ViewBuilder
    private func detailForm(_ sub: Subscription) -> some View {
        let daysLeft = sub.parsedExpiryDate.map {
            CalendarDay.daysBetween(from: nowProvider(), to: $0, timezone: timezone)
        }
        let expiryDisplay = sub.parsedExpiryDate.map {
            CalendarDay.formatYYYYMMDD($0, timezone: timezone)
        } ?? sub.expiryDate

        List {
            if let err = store.errorMessage {
                Section {
                    StatusBanner(
                        icon: "wifi.slash",
                        text: "详情刷新失败，当前显示缓存：\(err)",
                        tint: .orange,
                        actionTitle: "重试",
                        action: reload
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }
            }

            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(sub.name)
                        .font(.headline)
                        .accessibilityIdentifier("detail_sub_name")
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(Appearance.statusLabel(isActive: sub.isActive, daysLeft: daysLeft))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Appearance.statusColor(isActive: sub.isActive, daysLeft: daysLeft))
                            Text(expiryDisplay)
                                .font(.title3.weight(.semibold))
                                .monospacedDigit()
                            if sub.useLunar {
                                Label("农历周期", systemImage: "moon.stars")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if sub.amount != nil {
                            VStack(alignment: .trailing, spacing: 4) {
                                Text(CurrencyFormat.format(sub.amount, currency: sub.currency))
                                    .font(.title2.weight(.bold))
                                    .monospacedDigit()
                                Text("\(sub.currency) · \(sub.periodLabel)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } else {
                            Text("未定价")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("detail_pane_\(sub.id)")
            }

            Section("基本信息") {
                detailRow(label: "分类", value: sub.category.isEmpty ? "未分类" : sub.category)
                if !sub.customType.isEmpty {
                    detailRow(label: "类型", value: sub.customType)
                }
                detailRow(label: "周期模式", value: sub.subscriptionMode == "reset" ? "到期重置" : "循环订阅")
                detailRow(label: "自动续订", value: sub.autoRenew ? "已开启" : "已关闭")
                detailRow(label: "状态", value: sub.isActive ? "活跃" : "已停用")
                if let startDate = sub.startDate, !startDate.isEmpty {
                    detailRow(label: "开始日期", value: startDate, monospaced: true)
                }
                if !sub.notes.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("备注")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(sub.notes)
                            .font(.body)
                    }
                    .padding(.vertical, 2)
                }
            }

            Section("提醒规则") {
                if store.isLoadingRules && store.rules == nil {
                    ProgressView()
                } else if let rulesErr = store.rulesErrorMessage {
                    StatusBanner(
                        icon: "exclamationmark.triangle",
                        text: "加载提醒规则失败：\(rulesErr)",
                        tint: .orange,
                        actionTitle: "重试",
                        action: reload
                    )
                    .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                } else {
                    let activeRules = store.rules ?? sub.reminderRules
                    if activeRules.isEmpty {
                        Text("暂无自定义提醒规则")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(activeRules) { rule in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(rule.summaryText)
                                        .font(.body)
                                    Text(rule.isEnabled ? "已启用" : "已关闭")
                                        .font(.caption)
                                        .foregroundStyle(rule.isEnabled ? .green : .secondary)
                                }
                                Spacer()
                                if rule.acknowledgedAt != nil {
                                    Text("已确认")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }

            Section("付款记录") {
                if sub.paymentHistory.isEmpty {
                    Text("暂无付款记录")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(sub.paymentHistory) { payment in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(payment.date)
                                    .font(.body)
                                    .monospacedDigit()
                                if !payment.note.isEmpty {
                                    Text(payment.note)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(CurrencyFormat.format(payment.amount, currency: payment.currency))
                                .font(.body.weight(.semibold))
                                .monospacedDigit()
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            reload()
        }
    }

    private func detailRow(label: String, value: String, monospaced: Bool = false) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(monospaced ? .body.monospacedDigit() : .body)
                .foregroundStyle(.primary)
        }
    }
}
