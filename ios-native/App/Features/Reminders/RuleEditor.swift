import SwiftUI
import SubsTrackerCore

/// R01: Shared reminder rule editor supporting both:
/// - Draft mode (inside `SubscriptionEditor`, mutates binding locally without network writes)
/// - Live Detail mode (sheet from `SubscriptionDetail`, writes via `PUT /api/subscriptions/{subId}/reminders`,
///   supports preset apply & template save/apply with overwrite confirmation).
struct RuleEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics

    enum Mode {
        case draft(rules: Binding<[ReminderRule]>)
        case live(
            subscriptionID: String,
            onSaved: ([ReminderRule]) -> Void
        )
    }

    let mode: Mode
    let stamp: SessionStamp?
    let coordinator: SessionCoordinator
    @State private var loadingTemplates = true
    @State private var templateError: String?
    let allowAfterExpiry: Bool

    @State private var rules: [ReminderRule]
    @State private var templates: [ReminderRuleTemplate] = []
    @State private var editingRule: ReminderRule?
    @State private var isCreatingNewRule = false
    @State private var showingSaveTemplate = false
    @State private var templateName = ""
    @State private var pendingOverwriteTemplateName: String?
    @State private var isBusy = false
    @State private var statusMessage: String?
    @State private var statusIsError = false

    init(draftRules: Binding<[ReminderRule]>, stamp: SessionStamp?, coordinator: SessionCoordinator,
         bootstrapStore: BootstrapStore, allowAfterExpiry: Bool = true) {
        self.stamp = stamp
        self.coordinator = coordinator
        self._templates = State(initialValue: bootstrapStore.data?.config.reminderRuleTemplates ?? [])
        self.mode = .draft(rules: draftRules)
        self.allowAfterExpiry = allowAfterExpiry
        self._rules = State(initialValue: draftRules.wrappedValue)
    }

    init(
        subscriptionID: String,
        initialRules: [ReminderRule],
        stamp: SessionStamp?,
        coordinator: SessionCoordinator,
        bootstrapStore: BootstrapStore,
        allowAfterExpiry: Bool = true,
        onSaved: @escaping ([ReminderRule]) -> Void
    ) {
        self.stamp = stamp
        self.coordinator = coordinator
        self.mode = .live(subscriptionID: subscriptionID, onSaved: onSaved)
        self.allowAfterExpiry = allowAfterExpiry
        self._rules = State(initialValue: initialRules)
        self._templates = State(initialValue: bootstrapStore.data?.config.reminderRuleTemplates ?? [])
    }

    private var isLive: Bool {
        if case .live = mode { return true }
        return false
    }

    private var hasDuplicateIDs: Bool {
        let ids = rules.map(\.id)
        return Set(ids).count != ids.count
    }

    var body: some View {
        let form = Form {
            if let statusMessage {
                Section {
                    Label(statusMessage, systemImage: statusIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(statusIsError ? .red : .green)
                }
            }

            if hasDuplicateIDs {
                Section {
                    Label("存在重复的规则编号，请删除或重新添加后再保存。", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section {
                if rules.isEmpty {
                    Text("暂无提醒规则，点击下方按钮添加。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(Array(rules.enumerated()), id: \.offset) { idx, rule in
                        HStack(spacing: 12) {
                            Button {
                                isCreatingNewRule = false
                                editingRule = rule
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(rule.summaryText)
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                    Text(ruleDetailSubtitle(rule))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("rule_editor_row_\(idx)")

                            Toggle("", isOn: Binding(
                                get: { rules[idx].isEnabled },
                                set: { next in
                                    rules[idx] = copyRule(rules[idx], isEnabled: next)
                                }
                            ))
                            .labelsHidden()
                        }
                    }
                    .onDelete { offsets in
                        rules.remove(atOffsets: offsets)
                    }
                }

                Button {
                    isCreatingNewRule = true
                    editingRule = ReminderRule(
                        id: Self.generateRuleID(),
                        type: "before_expiry",
                        value: 3,
                        unit: "days",
                        matchMode: "exact",
                        repeatInWindow: "once",
                        repeatInterval: nil,
                        repeatUntil: "renewed",
                        isEnabled: true
                    )
                } label: {
                    Label("添加提醒规则", systemImage: "plus.circle")
                }
                .disabled(isBusy)
                .accessibilityIdentifier("rule_editor_add_button")
            } header: {
                Text("规则列表")
            } footer: {
                let base = isLive ? "点击规则可编辑；保存后将同步到服务端并更新设备提醒。" : "当前仅修改表单草稿，随订阅保存一同提交。"
                Text(allowAfterExpiry ? base : "\(base) 一次性订阅仅支持到期前或到期当天提醒。")
            }

            Section("快捷模板") {
                Button {
                    applyPreset()
                } label: {
                    Label("套用系统预设（提前 7、3、1 天及当天）", systemImage: "wand.and.stars")
                }
                .disabled(isBusy)
                .accessibilityIdentifier("rule_editor_preset_button")

                if isLive {
                    Button {
                        templateName = ""
                        showingSaveTemplate = true
                    } label: {
                        Label("另存为模板", systemImage: "square.and.arrow.down")
                    }
                    .disabled(isBusy || rules.isEmpty || loadingTemplates || templateError != nil)
                    .accessibilityIdentifier("rule_editor_save_template_button")
                }

                if loadingTemplates {
                    ProgressView("正在加载模板…")
                } else if let templateError {
                    Text(templateError).font(.footnote).foregroundStyle(.secondary)
                    Button("重新加载模板") { Task { await loadTemplates() } }
                } else if templates.isEmpty {
                    Text("暂无自定义模板").foregroundStyle(.secondary)
                }
                ForEach(templates) { tpl in
                    let count = tpl.applicableRules(allowAfterExpiry: allowAfterExpiry).count
                    Button {
                        applyTemplate(tpl)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tpl.name)
                                    .foregroundStyle(.primary)
                                Text(count == tpl.rules.count ? "\(count) 条规则" : "\(count) 条可用，已排除逾期提醒")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("套用")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.blue)
                        }
                    }
                    .disabled(isBusy || count == 0)
                    .accessibilityIdentifier("rule_template_\(tpl.id)")
                }
            }
        }
        .task { await loadTemplates() }
        .navigationTitle("管理提醒规则")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(isBusy)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                SystemToolbarAction(.cancel, "取消") { dismiss() }
                    .disabled(isBusy)
                    .accessibilityIdentifier("rule_editor_cancel_button")
                    .keyboardShortcut(.cancelAction)
            }
            ToolbarItem(placement: .confirmationAction) {
                SystemToolbarAction(.confirm, isLive ? "保存" : "完成", busy: isBusy) {
                    saveRules()
                }
                    .disabled(isBusy || hasDuplicateIDs)
                    .accessibilityIdentifier("rule_editor_save_button")
                    .keyboardShortcut("s", modifiers: .command)
            }
        }
        .sheet(item: $editingRule) { rule in
            RuleItemSheet(
                rule: rule,
                isNew: isCreatingNewRule,
                allowAfterExpiry: allowAfterExpiry,
                onSave: { updated in
                    if let idx = rules.firstIndex(where: { $0.id == updated.id }) {
                        rules[idx] = updated
                    } else {
                        rules.append(updated)
                    }
                }
            )
        }
        .sheet(isPresented: $showingSaveTemplate) {
            saveTemplateSheet
        }
        .alert(
            "覆盖同名模板？",
            isPresented: Binding(
                get: { pendingOverwriteTemplateName != nil },
                set: { if !$0 { pendingOverwriteTemplateName = nil } }
            )
        ) {
            Button("覆盖模板", role: .destructive) {
                if let name = pendingOverwriteTemplateName {
                    pendingOverwriteTemplateName = nil
                    commitTemplateSave(name: name, allowOverwrite: true)
                }
            }
            Button("取消", role: .cancel) {
                pendingOverwriteTemplateName = nil
            }
        } message: {
            Text("已存在名为「\(pendingOverwriteTemplateName ?? "")」的模板。取消将保留当前草稿。")
        }

        let adaptiveForm = form
            .centeredAdaptiveMaxWidth(layoutMetrics.editorFormMaxWidth)
            .background(Color(.systemGroupedBackground))

        NavigationStack { adaptiveForm }
    }

    @ViewBuilder
    private var saveTemplateSheet: some View {
        let sheetForm = Form {
            Section {
                TextField("模板名称（如 常用提醒）", text: $templateName)
                    .accessibilityIdentifier("rule_editor_template_name_field")
            } header: {
                Text("保存为模板")
            } footer: {
                Text("模板保存在实例配置中，可在其他订阅中一键套用。")
            }
        }
        .navigationTitle("另存为模板")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                SystemToolbarAction(.cancel, "取消") { showingSaveTemplate = false }
            }
            ToolbarItem(placement: .confirmationAction) {
                SystemToolbarAction(.confirm, "保存") {
                    let trimmed = templateName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    showingSaveTemplate = false
                    if templates.contains(where: { $0.name == trimmed }) {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            pendingOverwriteTemplateName = trimmed
                        }
                    } else {
                        commitTemplateSave(name: trimmed, allowOverwrite: false)
                    }
                }
                    .disabled(templateName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("rule_editor_template_confirm_button")
            }
        }

        NavigationStack { sheetForm }
    }

    private func ruleDetailSubtitle(_ rule: ReminderRule) -> String {
        var parts: [String] = []
        parts.append(rule.isEnabled ? "已启用" : "已关闭")
        if rule.type == "before_expiry" {
            parts.append(rule.matchMode == "range" ? "区间匹配" : "指定时刻")
        }
        if rule.type == "after_expiry" {
            let interval = (rule.repeatInterval ?? 0) > 0 ? rule.repeatInterval! : 24
            parts.append("每 \(interval) 小时")
            parts.append(rule.repeatUntil == "acknowledged" ? "确认后停止" : "续订后停止")
        } else if let mode = rule.repeatInWindow {
            parts.append(mode == "every_hour" ? "窗口内每小时" : "每日一次")
        }
        if rule.acknowledgedAt != nil {
            parts.append("已确认")
        }
        return parts.joined(separator: " · ")
    }

    private func loadTemplates() async {
        loadingTemplates = true
        defer { loadingTemplates = false }
        guard let stamp, await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient(), client.currentStamp == stamp else {
            templateError = "当前会话已失效，请重新登录"
            return
        }
        do {
            let config = try await ConfigRepository(client: client).getConfig()
            guard await coordinator.isCurrent(stamp: stamp), !Task.isCancelled else { return }
            let result = config.reminderTemplateResult
            templates = result.templates
            templateError = result.incomplete ? "部分模板格式异常，仅显示有效模板。" : nil
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            templateError = templates.isEmpty ? "无法加载自定义模板。" : "刷新失败，当前显示缓存模板。"
        }
    }

    private func applyTemplate(_ tpl: ReminderRuleTemplate) {
        let applicable = tpl.applicableRules(allowAfterExpiry: allowAfterExpiry)
        guard !applicable.isEmpty else { return }
        rules = SubscriptionDraft.cloneReminderRulesFresh(applicable)
        let hint = isLive ? "点击保存生效" : "点击完成后，随订阅保存生效"
        statusMessage = "已套用「\(tpl.name)」，\(hint)"
        statusIsError = false
    }

    private func applyPreset() {
        guard !isBusy else { return }
        guard case .live(let subID, _) = mode else {
            applyTemplate(.systemPreset)
            return
        }
        isBusy = true
        statusMessage = nil
        Task {
            guard let stamp,
                  await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                isBusy = false
                statusMessage = "当前会话已失效，请重新登录"
                statusIsError = true
                return
            }
            let repo = SubscriptionRepository(client: client)
            do {
                try await repo.applyPresetReminders(subID: subID)
                let updated = try await repo.getReminders(subID: subID)
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                rules = updated
                statusMessage = "已套用系统预设规则"
                statusIsError = false
            } catch {
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                statusMessage = error.localizedDescription
                statusIsError = true
            }
            isBusy = false
        }
    }

    private func commitTemplateSave(name: String, allowOverwrite: Bool) {
        guard isLive, !isBusy, !loadingTemplates, templateError == nil else { return }
        isBusy = true
        statusMessage = nil
        let clonedRules = rules.map {
            ReminderRule(
                id: Self.generateRuleID(),
                type: $0.type,
                value: $0.value,
                unit: $0.unit,
                matchMode: $0.matchMode,
                repeatInWindow: $0.repeatInWindow,
                repeatInterval: $0.repeatInterval,
                repeatUntil: $0.repeatUntil,
                isEnabled: $0.isEnabled
            )
        }
        var nextTemplates = templates
        if allowOverwrite, let idx = nextTemplates.firstIndex(where: { $0.name == name }) {
            nextTemplates[idx] = ReminderRuleTemplate(id: nextTemplates[idx].id, name: name, rules: clonedRules)
        } else {
            nextTemplates.append(ReminderRuleTemplate(id: "tpl-\(Self.randomHex(8))", name: name, rules: clonedRules))
        }

        Task {
            guard let stamp,
                  await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                isBusy = false
                statusMessage = "当前会话已失效，请重新登录"
                statusIsError = true
                return
            }
            do {
                let savedConfig = try await ConfigRepository(client: client).saveReminderRuleTemplates(nextTemplates)
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                templates = savedConfig.reminderRuleTemplates.isEmpty ? nextTemplates : savedConfig.reminderRuleTemplates
                statusMessage = "已保存模板「\(name)」"
                statusIsError = false
            } catch {
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                statusMessage = error.localizedDescription
                statusIsError = true
            }
            isBusy = false
        }
    }

    private func saveRules() {
        guard !hasDuplicateIDs else { return }
        switch mode {
        case .draft(let binding):
            binding.wrappedValue = rules
            dismiss()
        case .live(let subID, let onSaved):
            guard !isBusy else { return }
            isBusy = true
            statusMessage = nil
            Task {
                guard let stamp,
                      await coordinator.isCurrent(stamp: stamp),
                      let client = await coordinator.currentClient() else {
                    isBusy = false
                    statusMessage = "当前会话已失效，请重新登录"
                    statusIsError = true
                    return
                }
                do {
                    let saved = try await SubscriptionRepository(client: client).replaceReminders(subID: subID, rules: rules)
                    guard await coordinator.isCurrent(stamp: stamp) else { return }
                    onSaved(saved)
                    dismiss()
                } catch {
                    guard await coordinator.isCurrent(stamp: stamp) else { return }
                    statusMessage = error.localizedDescription
                    statusIsError = true
                    isBusy = false
                }
            }
        }
    }

    private func copyRule(_ r: ReminderRule, isEnabled: Bool) -> ReminderRule {
        ReminderRule(
            id: r.id, type: r.type, value: r.value, unit: r.unit,
            matchMode: r.matchMode, repeatInWindow: r.repeatInWindow,
            repeatInterval: r.repeatInterval, repeatUntil: r.repeatUntil,
            isEnabled: isEnabled, createdAt: r.createdAt, acknowledgedAt: r.acknowledgedAt
        )
    }

    static func randomHex(_ count: Int) -> String {
        let chars = Array("0123456789abcdef")
        return String((0..<count).map { _ in chars.randomElement()! })
    }

    static func generateRuleID() -> String {
        "rule-\(randomHex(12))"
    }
}

private struct RuleItemSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics

    let ruleID: String
    let isNew: Bool
    let allowAfterExpiry: Bool
    let createdAt: String?
    let acknowledgedAt: String?
    let onSave: (ReminderRule) -> Void

    @State private var type: String
    @State private var value: Int
    @State private var unit: String
    @State private var matchMode: String
    @State private var repeatInWindow: String
    @State private var repeatInterval: Int
    @State private var repeatUntil: String
    @State private var isEnabled: Bool

    init(rule: ReminderRule, isNew: Bool, allowAfterExpiry: Bool = true, onSave: @escaping (ReminderRule) -> Void) {
        self.ruleID = rule.id
        self.isNew = isNew
        self.allowAfterExpiry = allowAfterExpiry
        self.createdAt = rule.createdAt
        self.acknowledgedAt = rule.acknowledgedAt
        self.onSave = onSave
        let initialType = (!allowAfterExpiry && rule.type == "after_expiry") ? "before_expiry" : rule.type
        self._type = State(initialValue: initialType)
        self._value = State(initialValue: max(0, rule.value))
        self._unit = State(initialValue: rule.unit == "hours" ? "hours" : "days")
        self._matchMode = State(initialValue: rule.matchMode ?? "exact")
        self._repeatInWindow = State(initialValue: rule.repeatInWindow ?? "once")
        self._repeatInterval = State(initialValue: max(1, rule.repeatInterval ?? 24))
        self._repeatUntil = State(initialValue: rule.repeatUntil)
        self._isEnabled = State(initialValue: rule.isEnabled)
    }

    var body: some View {
        let form = Form {
            Section("触发条件") {
                Picker("触发类型", selection: $type) {
                    Text("到期前").tag("before_expiry")
                    Text("到期当天").tag("on_expiry")
                    if allowAfterExpiry {
                        Text("逾期后").tag("after_expiry")
                    }
                }
                .accessibilityIdentifier("rule_editor_type_picker")

                if type != "on_expiry" {
                    Picker("单位", selection: $unit) {
                        Text("天").tag("days")
                        Text("小时").tag("hours")
                    }
                    .pickerStyle(.segmented)

                    Stepper(value: $value, in: 0...365) {
                        HStack {
                            Text(type == "after_expiry" ? "逾期偏移" : "提前时间")
                            Spacer()
                            Text("\(value) \(unit == "hours" ? "小时" : "天")")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    .accessibilityIdentifier("rule_editor_value_field")
                }

                if type == "before_expiry" {
                    Picker("匹配模式", selection: $matchMode) {
                        Text("指定时刻").tag("exact")
                        Text("区间内持续").tag("range")
                    }
                    .pickerStyle(.segmented)
                }
            }

            Section("重复策略") {
                if type == "after_expiry" {
                    Stepper(value: $repeatInterval, in: 1...168) {
                        HStack {
                            Text("重复间隔（小时）")
                            Spacer()
                            Text("每 \(repeatInterval) 小时")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }
                    Picker("停止条件", selection: $repeatUntil) {
                        Text("续订后停止").tag("renewed")
                        Text("确认已处理后停止").tag("acknowledged")
                    }
                } else {
                    Picker("窗口内频率", selection: $repeatInWindow) {
                        Text("每日一次").tag("once")
                        Text("每允许时段").tag("every_hour")
                    }
                    .pickerStyle(.segmented)
                }

                Toggle("启用此规则", isOn: $isEnabled)
            }
        }
        .navigationTitle(isNew ? "新建提醒规则" : "编辑提醒规则")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                SystemToolbarAction(.cancel, "取消") { dismiss() }
            }
            ToolbarItem(placement: .confirmationAction) {
                SystemToolbarAction(.confirm, "确定") {
                    let result = ReminderRule(
                        id: ruleID,
                        type: type,
                        value: type == "on_expiry" ? 0 : value,
                        unit: type == "on_expiry" ? "days" : unit,
                        matchMode: type == "before_expiry" ? matchMode : nil,
                        repeatInWindow: type == "after_expiry" ? nil : repeatInWindow,
                        repeatInterval: type == "after_expiry" ? repeatInterval : nil,
                        repeatUntil: type == "after_expiry" ? repeatUntil : "renewed",
                        isEnabled: isEnabled,
                        createdAt: createdAt,
                        acknowledgedAt: acknowledgedAt
                    )
                    onSave(result)
                    dismiss()
                }
                    .accessibilityIdentifier("rule_item_done_button")
            }
        }

        let adaptiveItemForm = form
            .centeredAdaptiveMaxWidth(layoutMetrics.editorFormMaxWidth)
            .background(Color(.systemGroupedBackground))

        NavigationStack { adaptiveItemForm }
    }
}
