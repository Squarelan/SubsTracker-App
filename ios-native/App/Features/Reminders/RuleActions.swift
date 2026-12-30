import SwiftUI
import SubsTrackerCore

/// R02: Interactive reminder rules section embedded in `SubscriptionDetail`.
/// Supports inline enable/disable (with rollback on failure), overdue rule acknowledgement,
/// swipe-to-delete, and device notification reconcile status feedback.
struct RuleActionsSection: View {
    let subscriptionID: String
    let rules: [ReminderRule]
    let isLoading: Bool
    let errorMessage: String?
    let stamp: SessionStamp?
    let coordinator: SessionCoordinator
    let onManageRules: () -> Void
    let onRetryLoad: () -> Void
    let onRulesMutated: (String) async -> Void
    let onFeedback: (String, Bool) -> Void

    @State private var busyRuleIDs: Set<String> = []
    @State private var localOverrides: [String: Bool] = [:]

    var body: some View {
        Section {
            if isLoading && rules.isEmpty {
                ProgressView()
            } else if let errorMessage {
                StatusBanner(
                    icon: "exclamationmark.triangle",
                    text: "加载提醒规则失败：\(errorMessage)",
                    tint: .orange,
                    actionTitle: "重试",
                    action: onRetryLoad
                )
                .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
            } else if rules.isEmpty {
                Text("暂无自定义提醒规则")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(rules) { rule in
                    ruleRow(rule)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) {
                                deleteRule(rule)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                            .disabled(busyRuleIDs.contains(rule.id))
                        }
                        .contextMenu {
                            let isOn = localOverrides[rule.id] ?? rule.isEnabled
                            let isAcked = !(rule.acknowledgedAt ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            Button {
                                toggleRule(rule, nextEnabled: !isOn)
                            } label: {
                                Label(isOn ? "停用规则" : "启用规则",
                                      systemImage: isOn ? "pause.circle" : "play.circle")
                            }
                            .disabled(busyRuleIDs.contains(rule.id))
                            if rule.type == "after_expiry" && isOn && !isAcked {
                                Button {
                                    acknowledge(rule)
                                } label: {
                                    Label("确认已处理", systemImage: "checkmark.circle")
                                }
                                .disabled(busyRuleIDs.contains(rule.id))
                            }
                            Divider()
                            Button(role: .destructive) {
                                deleteRule(rule)
                            } label: {
                                Label("删除规则", systemImage: "trash")
                            }
                            .disabled(busyRuleIDs.contains(rule.id))
                        }
                }
            }
        } header: {
            HStack {
                Text("提醒规则")
                Spacer()
                Button("管理规则") {
                    onManageRules()
                }
                .font(.footnote.weight(.semibold))
                .textCase(nil)
                .accessibilityIdentifier("detail_manage_rules_button")
            }
        }
    }

    @ViewBuilder
    private func ruleRow(_ rule: ReminderRule) -> some View {
        let isBusy = busyRuleIDs.contains(rule.id)
        let isOn = localOverrides[rule.id] ?? rule.isEnabled
        let isAcked = !(rule.acknowledgedAt ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(rule.summaryText)
                        .font(.body)
                    HStack(spacing: 6) {
                        Text(isOn ? "已启用" : "已关闭")
                            .font(.caption)
                            .foregroundStyle(isOn ? .green : .secondary)
                        if isAcked {
                            Text("· 已确认")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                if isBusy {
                    ProgressView()
                } else {
                    Toggle("", isOn: Binding(
                        get: { isOn },
                        set: { next in
                            toggleRule(rule, nextEnabled: next)
                        }
                    ))
                    .labelsHidden()
                    .accessibilityIdentifier("rule_toggle_\(rule.id)")
                }
            }

            if rule.type == "after_expiry" && isOn && !isAcked {
                Button {
                    acknowledge(rule)
                } label: {
                    Label("确认已处理", systemImage: "checkmark.circle")
                        .font(.footnote.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .tint(.orange)
                .disabled(isBusy)
                .accessibilityIdentifier("rule_ack_\(rule.id)")
            }
        }
        .padding(.vertical, 2)
    }

    private func toggleRule(_ rule: ReminderRule, nextEnabled: Bool) {
        guard !busyRuleIDs.contains(rule.id) else { return }
        let previous = localOverrides[rule.id] ?? rule.isEnabled
        localOverrides[rule.id] = nextEnabled
        busyRuleIDs.insert(rule.id)

        Task {
            guard let stamp,
                  await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                localOverrides[rule.id] = previous
                busyRuleIDs.remove(rule.id)
                return
            }
            do {
                _ = try await SubscriptionRepository(client: client).updateReminderRule(
                    subID: subscriptionID,
                    ruleID: rule.id,
                    payload: ["isEnabled": nextEnabled]
                )
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                localOverrides.removeValue(forKey: rule.id)
                busyRuleIDs.remove(rule.id)
                await onRulesMutated(nextEnabled ? "已启用提醒规则" : "已关闭提醒规则")
            } catch {
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                localOverrides[rule.id] = previous
                busyRuleIDs.remove(rule.id)
                onFeedback("更新规则失败：\(error.localizedDescription)", true)
            }
        }
    }

    private func acknowledge(_ rule: ReminderRule) {
        guard !busyRuleIDs.contains(rule.id) else { return }
        busyRuleIDs.insert(rule.id)

        Task {
            guard let stamp,
                  await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                busyRuleIDs.remove(rule.id)
                return
            }
            do {
                try await SubscriptionRepository(client: client).acknowledgeRule(
                    subID: subscriptionID,
                    ruleID: rule.id
                )
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                busyRuleIDs.remove(rule.id)
                await onRulesMutated("已确认逾期提醒")
            } catch {
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                busyRuleIDs.remove(rule.id)
                onFeedback("确认失败：\(error.localizedDescription)", true)
            }
        }
    }

    private func deleteRule(_ rule: ReminderRule) {
        guard !busyRuleIDs.contains(rule.id) else { return }
        busyRuleIDs.insert(rule.id)

        Task {
            guard let stamp,
                  await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                busyRuleIDs.remove(rule.id)
                return
            }
            do {
                try await SubscriptionRepository(client: client).deleteReminderRule(
                    subID: subscriptionID,
                    ruleID: rule.id
                )
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                busyRuleIDs.remove(rule.id)
                await onRulesMutated("已删除提醒规则")
            } catch {
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                busyRuleIDs.remove(rule.id)
                onFeedback("删除规则失败：\(error.localizedDescription)", true)
            }
        }
    }
}
