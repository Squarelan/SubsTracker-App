import SwiftUI
import SubsTrackerCore

/// S04 / S05: Shared native Form editor for create, clone, and edit flows.
struct SubscriptionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics
    @EnvironmentObject private var iconStore: SubscriptionIconStore

    let mode: SubscriptionFormMode
    let timezone: String
    let stamp: SessionStamp?
    let coordinator: SessionCoordinator
    let bootstrapStore: BootstrapStore
    var unknownWriteTracker: PendingUnknownWriteTracker? = nil
    let onSaved: (Subscription) -> Void

    @State private var draft: SubscriptionDraft
    @State private var icon: SubscriptionIcon
    @State private var originalIcon: SubscriptionIcon
    private let editingSubscription: Subscription?
    private let initialFingerprint: String
    private let referenceNow: Date

    @State private var saveGuard: SubscriptionSaveGuard
    @State private var guardState: WriteOutcomeState = .idle
    @State private var validationErrors: [String: String] = [:]
    @State private var showingDiscardConfirm = false
    @State private var showingManualOverrideConfirm = false
    @State private var showingOnceDeleteConfirm = false
    @State private var onceDeleteConfirmIsExpired = false
    @State private var showingLifetimeClearConfirm = false
    @State private var remoteDeleted = false
    @State private var savedSubPendingIcon: Subscription?
    @State private var iconSyncErrorMessage: String?
    @State private var iconConflictError: IconConflictError?
    @State private var isRetryingIcon = false

    private enum Tool: String, Identifiable {
        case category, rules, calculator, startDate, expiryDate, icon
        var id: String { rawValue }
    }
    @State private var tool: Tool?
    @State private var newCategoryName = ""
    @State private var categoryBusy = false
    @State private var categoryError: String?

    init(
        editingSubscription: Subscription? = nil,
        cloneFrom: Subscription? = nil,
        timezone: String,
        stamp: SessionStamp?,
        coordinator: SessionCoordinator,
        bootstrapStore: BootstrapStore,
        unknownWriteTracker: PendingUnknownWriteTracker? = nil,
        now: Date = Date(),
        onSaved: @escaping (Subscription) -> Void
    ) {
        let initial = SubscriptionDraft(
            editingSubscription: editingSubscription,
            cloneFrom: cloneFrom,
            timezone: timezone,
            now: now
        )
        self.editingSubscription = editingSubscription
        self.referenceNow = now
        let remoteIconPref = editingSubscription?.iconState?.icon ?? cloneFrom?.iconState?.icon
        let stored: SubscriptionIcon
        if let remoteIconPref {
            stored = SubscriptionIcon(preference: remoteIconPref)
        } else {
            stored = SubscriptionIcon.load(stamp?.serverID, editingSubscription?.id ?? cloneFrom?.id)
        }
        self._originalIcon = State(initialValue: stored)
        self._icon = State(initialValue: stored)
        self.mode = initial.mode
        self.timezone = timezone
        self.stamp = stamp
        self.coordinator = coordinator
        self.bootstrapStore = bootstrapStore
        self.unknownWriteTracker = unknownWriteTracker
        self.onSaved = onSaved
        self._draft = State(initialValue: initial)
        self.initialFingerprint = initial.fingerprint()
        let existingIDs = Set((bootstrapStore.data?.subscriptions ?? []).map(\.id))
        let initialGuard = SubscriptionSaveGuard(
            mode: initial.mode,
            editingID: initial.editingID,
            existingSubscriptionIDs: existingIDs,
            baselineSubscription: editingSubscription,
            cloneSourceID: cloneFrom?.id,
            stamp: stamp,
            tracker: unknownWriteTracker
        )
        self._saveGuard = State(initialValue: initialGuard)
        self._guardState = State(initialValue: initialGuard.state)
    }

    private var automaticIcon: SubscriptionIcon {
        .automatic(draft.name, draft.customType, draft.category)
    }

    private var isDirty: Bool {
        draft.fingerprint() != initialFingerprint || icon != originalIcon
    }

    private var isSubmitting: Bool {
        guardState.isSubmitting
    }

    private var saveDisabled: Bool {
        remoteDeleted || !guardState.canSubmit
    }

    private var navTitle: String {
        switch mode {
        case .create: return "新建订阅"
        case .clone: return "克隆订阅"
        case .edit: return "编辑订阅"
        }
    }

    private var availableCategories: [String] {
        var set = Set(bootstrapStore.data?.categories ?? [])
        let current = draft.category.trimmingCharacters(in: .whitespacesAndNewlines)
        if !current.isEmpty { set.insert(current) }
        return set.sorted()
    }

    var body: some View {
        let baseForm = Form {
            editorTopSections
            editorInfoSection
            editorAmountSection
            editorCalendarSection
            editorReminderAndAdvancedSections
        }
        let observedForm = attachEditorObservers(to: baseForm)
        let adaptiveForm = attachEditorAlerts(to: observedForm)
            .scrollDismissesKeyboard(.immediately)
            .centeredAdaptiveMaxWidth(layoutMetrics.editorFormMaxWidth)
            .background(Color(.systemGroupedBackground))

        NavigationStack { adaptiveForm }
            .sheet(item: $tool) { selection in
                editorToolSheet(selection)
            }
    }

    @ViewBuilder
    private var editorTopSections: some View {
        if remoteDeleted {
            Section {
                Label("该订阅已在服务端删除，已保留当前草稿内容供复制参考，禁止覆盖新建。", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }

        if let pendingSub = savedSubPendingIcon, let msg = iconSyncErrorMessage {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label(msg, systemImage: "icloud.and.arrow.up")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("editor_icon_pending_banner")
                    HStack(spacing: 12) {
                        Button(isRetryingIcon ? "同步中…" : "立即重试图标") {
                            retryPendingIcon(for: pendingSub)
                        }
                        .disabled(isRetryingIcon)
                        Button("稍后自动同步并关闭") {
                            onSaved(pendingSub)
                            dismiss()
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }

        if case .failed(let msg) = guardState {
            Section {
                Label(msg, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("editor_error_banner")
            }
        } else if case .unknown(let info) = guardState {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label(info.message, systemImage: "questionmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("editor_unknown_banner")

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
                        .accessibilityIdentifier("editor_verify_button")

                        if info.requiresManualOverride {
                            Button("解锁重试", role: .destructive) {
                                showingManualOverrideConfirm = true
                            }
                            .font(.footnote)
                            .disabled(info.isVerifying)
                            .accessibilityIdentifier("editor_manual_unlock_button")
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var editorInfoSection: some View {
        Section("基本信息") {
            VStack(alignment: .leading, spacing: 4) {
                TextField("订阅名称（必填）", text: $draft.name)
                    .accessibilityIdentifier("editor_name_field")
                if let err = validationErrors["name"] {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
            }

            Button {
                tool = .icon
            } label: {
                HStack {
                    SubscriptionBadge(choice: icon, automatic: automaticIcon)
                    Text("订阅图标").foregroundStyle(.primary)
                    Spacer()
                    Text(icon == SubscriptionIcon() ? "自动" : "自定义").foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
            }
            .accessibilityIdentifier("subscription_icon_button")

            TextField("自定义类型（可选，如 云存储 / AI）", text: $draft.customType)
                .accessibilityIdentifier("editor_type_field")

            Picker("分类", selection: $draft.category) {
                Text("未分类").tag("")
                ForEach(availableCategories, id: \.self) { cat in
                    Text(cat).tag(cat)
                }
            }
            .accessibilityIdentifier("editor_category_picker")

            Button {
                newCategoryName = ""
                categoryError = nil
                tool = .category
            } label: {
                Label("新增分类", systemImage: "folder.badge.plus")
            }
            .disabled(categoryBusy || isSubmitting)
            .accessibilityIdentifier("editor_add_category_button")

            if let categoryError {
                Text(categoryError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder
    private var editorAmountSection: some View {
        AmountInputSection(
            amountText: $draft.amountText,
            currency: $draft.currency,
            openKeypad: { tool = .calculator }
        )
        if let amtErr = validationErrors["amount"] {
            Section {
                Text(amtErr).font(.caption).foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder
    private var editorCalendarSection: some View {
        calendarSection
        if let pErr = validationErrors["period"] ?? validationErrors["expiry"] ?? validationErrors["start"] {
            Section {
                Text(pErr).font(.caption).foregroundStyle(.red)
            }
        }
    }

    @ViewBuilder
    private var editorReminderAndAdvancedSections: some View {
        if draft.subscriptionMode != "lifetime" {
            reminderRulesSection
            if let ruleErr = validationErrors["reminderRules"] {
                Section {
                    Text(ruleErr).font(.caption).foregroundStyle(.red)
                }
            }
        }

        advancedSection
    }

    private func attachEditorObservers<Content: View>(to content: Content) -> some View {
        content
            .onAppear {
                if let editingSubscription,
                   let effective = iconStore.effectiveState(serverID: stamp?.serverID, subscription: editingSubscription) {
                    let effectiveIcon = SubscriptionIcon(preference: effective.icon)
                    if icon == originalIcon {
                        icon = effectiveIcon
                        originalIcon = effectiveIcon
                    }
                }
            }
            .onChange(of: draft.expiryDateString) { _, _ in draft.deleteConfirmed = false }
            .onChange(of: draft.expiryAction) { _, _ in draft.deleteConfirmed = false }
            .onChange(of: draft.isActive) { _, _ in draft.deleteConfirmed = false }
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(isDirty || isSubmitting)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SystemToolbarAction(.cancel, "取消") {
                        if isDirty && !isSubmitting {
                            showingDiscardConfirm = true
                        } else if !isSubmitting {
                            dismiss()
                        }
                    }
                    .disabled(isSubmitting)
                    .accessibilityIdentifier("editor_cancel_button")
                    .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    SystemToolbarAction(.confirm, "保存", busy: isSubmitting) {
                        submit()
                    }
                    .disabled(saveDisabled)
                    .accessibilityIdentifier("editor_save_button")
                    .keyboardShortcut("s", modifiers: .command)
                }
            }
    }

    private func attachEditorAlerts<Content: View>(to content: Content) -> some View {
        content
            .alert(
                "放弃未保存的更改？",
                isPresented: $showingDiscardConfirm
            ) {
                Button("放弃更改", role: .destructive) {
                    dismiss()
                }
                Button("继续编辑", role: .cancel) {}
            } message: {
                Text("当前表单包含未保存的修改。若已新增分类，该分类已独立保存在服务端。")
            }
            .alert("到期后移入回收站？", isPresented: $showingOnceDeleteConfirm) {
                Button("确认自动删除", role: .destructive) {
                    draft.deleteConfirmed = true
                    submitConfirmed()
                }
                .accessibilityIdentifier("editor_confirm_once_delete_button")
                Button("取消", role: .cancel) {}
            } message: {
                Text(
                    onceDeleteConfirmIsExpired
                        ? "该一次性订阅已过期，确认后保存可能立即移入回收站（7 天内可恢复），是否继续？"
                        : "到期次日将按实例时区移入回收站，7 天内可恢复，历史实付始终保留。"
                )
            }
            .alert("切换为永久买断？", isPresented: $showingLifetimeClearConfirm) {
                Button("继续切换") {
                    submitConfirmed()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("切换为永久模式将清空到期日与提醒规则，是否继续？")
            }
            .alert("确认重复风险并解锁重试？", isPresented: $showingManualOverrideConfirm) {
                Button("取消", role: .cancel) {}
                Button("我已核实，解锁重试", role: .destructive) {
                    saveGuard.unlockRetryAfterManualConfirmation(stamp: stamp)
                    guardState = saveGuard.state
                }
            } message: {
                Text("系统尚未确认上一笔提交是否已在服务端落库（可能存在延迟或外部变更）。再次提交可能导致重复创建或覆盖，请核实后再解锁。")
            }
            .alert(
                "图标版本冲突",
                isPresented: Binding(
                    get: { iconConflictError != nil },
                    set: { if !$0 { iconConflictError = nil } }
                ),
                presenting: iconConflictError
            ) { _ in
                Button("采用服务器版本", role: .cancel) {
                    if let pendingSub = savedSubPendingIcon, let stamp {
                        iconStore.resolveConflictAcceptServer(serverID: stamp.serverID, subscriptionID: pendingSub.id)
                        iconConflictError = nil
                        onSaved(pendingSub)
                        dismiss()
                    } else {
                        iconConflictError = nil
                    }
                }
                Button("保留本机覆盖", role: .destructive) {
                    let targetSub = savedSubPendingIcon
                    iconConflictError = nil
                    if let targetSub, let stamp {
                        Task {
                            isRetryingIcon = true
                            defer { isRetryingIcon = false }
                            do {
                                _ = try await iconStore.resolveConflictOverwrite(
                                    serverID: stamp.serverID,
                                    subscriptionID: targetSub.id,
                                    stamp: stamp,
                                    coordinator: coordinator
                                )
                                onSaved(targetSub)
                                dismiss()
                            } catch let nextConflict as IconConflictError {
                                iconConflictError = nextConflict
                            } catch {
                                iconSyncErrorMessage = "订阅已保存，图标覆盖失败：\(error.localizedDescription)"
                            }
                        }
                    }
                }
            } message: { conflict in
                Text(conflict.message)
            }
    }

    @ViewBuilder
    private func editorToolSheet(_ selection: Tool) -> some View {
        switch selection {
        case .icon:
            SubscriptionIconPicker(
                choice: icon,
                automatic: automaticIcon,
                matchFields: [draft.name, draft.customType, draft.category],
                initialPreference: icon.toPreference()
            ) { icon = $0 }
        case .category:
            addCategorySheet
        case .rules:
            RuleEditor(draftRules: $draft.rules, stamp: stamp, coordinator: coordinator,
                       bootstrapStore: bootstrapStore, allowAfterExpiry: draft.subscriptionMode != "once")
        case .calculator:
            MathKeypadSheet(initialExpression: draft.amountText, currency: draft.currency) {
                draft.amountText = $0
            }
        case .expiryDate:
            DualCalendarSheet(title: "选择到期日期", dateString: $draft.expiryDateString, preferLunar: draft.useLunar)
        case .startDate:
            DualCalendarSheet(
                title: "选择开始日期",
                dateString: Binding(
                    get: { draft.startDateString ?? draft.expiryDateString },
                    set: { draft.startDateString = $0 }
                ),
                preferLunar: draft.useLunar
            )
        }
    }

    @ViewBuilder
    private var addCategorySheet: some View {
        let sheetForm = Form {
            Section {
                TextField("分类名称", text: $newCategoryName)
                    .accessibilityIdentifier("new_category_field")
            } header: {
                Text("新增分类")
            } footer: {
                Text("分类会独立写入服务端，即使取消当前订阅表单也不会回滚。")
            }
            if let categoryError {
                Section {
                    Text(categoryError).font(.footnote).foregroundStyle(.red)
                }
            }
        }
        .navigationTitle("新增分类")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                SystemToolbarAction(.cancel, "取消") { tool = nil }
                    .disabled(categoryBusy)
            }
            ToolbarItem(placement: .confirmationAction) {
                SystemToolbarAction(.confirm, "创建") {
                    createCategory()
                }
                    .disabled(categoryBusy || newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("new_category_create_button")
            }
        }

        NavigationStack { sheetForm }
    }

    private func createCategory() {
        let trimmed = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !categoryBusy else { return }
        categoryBusy = true
        categoryError = nil
        Task {
            guard let stamp,
                  await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                categoryBusy = false
                categoryError = "当前会话已失效，请重新登录"
                return
            }
            do {
                try await SubscriptionRepository(client: client).createCategory(name: trimmed)
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                bootstrapStore.appendCategoryIfMissing(trimmed)
                draft.category = trimmed
                categoryBusy = false
                tool = nil
            } catch {
                guard await coordinator.isCurrent(stamp: stamp) else { return }
                categoryBusy = false
                categoryError = error.localizedDescription
            }
        }
    }

    private func submit() {
        guard saveGuard.canSubmit, !remoteDeleted else { return }
        if icon != originalIcon, draft.fingerprint() == initialFingerprint,
           let editingSubscription, let stamp {
            let pref = icon.toPreference()
            if bootstrapStore.data?.supportsSubscriptionIcons == true {
                guardState = .submitting
                let expectedRev = iconStore.effectiveState(serverID: stamp.serverID, subscription: editingSubscription)?.revision
                    ?? editingSubscription.iconState?.revision
                    ?? 0
                let mutationID = UUID().uuidString.lowercased()
                Task {
                    guard await coordinator.isCurrent(stamp: stamp),
                          let client = await coordinator.currentClient() else {
                        guardState = .failed("当前会话已失效，请重新登录")
                        return
                    }
                    do {
                        let state = try await SubscriptionRepository(client: client).putIcon(
                            subID: editingSubscription.id,
                            expectedRevision: expectedRev,
                            mutationID: mutationID,
                            icon: pref
                        )
                        SubscriptionIcon().save(stamp.serverID, editingSubscription.id)
                        iconStore.saveConfirmed(serverID: stamp.serverID, subscriptionID: editingSubscription.id, state: state)
                        guardState = .committed(editingSubscription)
                        onSaved(editingSubscription)
                        dismiss()
                    } catch let conflict as IconConflictError {
                        iconStore.recordConflict(
                            serverID: stamp.serverID,
                            record: IconConflictRecord(
                                subscriptionID: editingSubscription.id,
                                localIcon: pref,
                                localMutationID: mutationID,
                                localExpectedRevision: expectedRev,
                                serverState: conflict.serverState,
                                message: conflict.message
                            )
                        )
                        savedSubPendingIcon = editingSubscription
                        iconSyncErrorMessage = "图标存在版本冲突，请选择保留版本"
                        guardState = .idle
                        iconConflictError = conflict
                    } catch {
                        iconStore.queuePending(
                            serverID: stamp.serverID,
                            subscriptionID: editingSubscription.id,
                            expectedRevision: expectedRev,
                            icon: pref,
                            mutationID: mutationID
                        )
                        savedSubPendingIcon = editingSubscription
                        iconSyncErrorMessage = "图标已加入待同步队列，网络恢复后自动补传（\(error.localizedDescription)）"
                        guardState = .idle
                    }
                }
            } else {
                icon.save(stamp.serverID, editingSubscription.id)
                onSaved(editingSubscription)
                dismiss()
            }
            return
        }
        let errors = draft.validate()
        validationErrors = errors
        guard errors.isEmpty else {
            guardState = .failed(errors.values.first ?? "请检查表单输入")
            return
        }

        if case .required(let isAlreadyExpired, _) = draft.onceAutoDeleteConfirmation(
            isEdit: mode == .edit,
            editing: editingSubscription,
            timezone: timezone,
            now: referenceNow
        ) {
            onceDeleteConfirmIsExpired = isAlreadyExpired
            showingOnceDeleteConfirm = true
            return
        }
        if draft.subscriptionMode == "lifetime", mode == .edit,
           let orig = editingSubscription, orig.subscriptionMode != "lifetime",
           (!orig.reminderRules.isEmpty || !orig.expiryDate.isEmpty) {
            showingLifetimeClearConfirm = true
            return
        }
        submitConfirmed()
    }

    private func submitConfirmed() {
        guardState = .submitting
        let payload = draft.toPayload()
        Task {
            let outcome = await saveGuard.submit(
                payload: payload,
                stamp: stamp,
                coordinator: coordinator
            )
            remoteDeleted = saveGuard.remoteDeleted
            guardState = outcome
            if case .committed(let saved) = outcome {
                if let stamp, icon != originalIcon {
                    let pref = icon.toPreference()
                    if bootstrapStore.data?.supportsSubscriptionIcons == true,
                       let client = await coordinator.currentClient() {
                        let expectedRev = saved.iconState?.revision ?? editingSubscription?.iconState?.revision ?? 0
                        let mutationID = UUID().uuidString.lowercased()
                        do {
                            let state = try await SubscriptionRepository(client: client).putIcon(
                                subID: saved.id,
                                expectedRevision: expectedRev,
                                mutationID: mutationID,
                                icon: pref
                            )
                            SubscriptionIcon().save(stamp.serverID, saved.id)
                            iconStore.saveConfirmed(serverID: stamp.serverID, subscriptionID: saved.id, state: state)
                        } catch let conflict as IconConflictError {
                            iconStore.recordConflict(
                                serverID: stamp.serverID,
                                record: IconConflictRecord(
                                    subscriptionID: saved.id,
                                    localIcon: pref,
                                    localMutationID: mutationID,
                                    localExpectedRevision: expectedRev,
                                    serverState: conflict.serverState,
                                    message: conflict.message
                                )
                            )
                            savedSubPendingIcon = saved
                            iconSyncErrorMessage = "订阅已保存，图标存在版本冲突，请选择保留版本"
                            iconConflictError = conflict
                            return
                        } catch {
                            iconStore.queuePending(
                                serverID: stamp.serverID,
                                subscriptionID: saved.id,
                                expectedRevision: expectedRev,
                                icon: pref,
                                mutationID: mutationID
                            )
                            savedSubPendingIcon = saved
                            iconSyncErrorMessage = "订阅已保存，图标待同步（\(error.localizedDescription)）"
                            return
                        }
                    } else {
                        icon.save(stamp.serverID, saved.id)
                    }
                }
                onSaved(saved)
                dismiss()
            }
        }
    }

    private func retryPendingIcon(for saved: Subscription) {
        guard !isRetryingIcon, let stamp else { return }
        isRetryingIcon = true
        Task {
            defer { isRetryingIcon = false }
            let summary = await iconStore.flushPending(
                stamp: stamp,
                coordinator: coordinator,
                supportsRemote: bootstrapStore.data?.supportsSubscriptionIcons == true
            )
            if summary.applied > 0 {
                SubscriptionIcon().save(stamp.serverID, saved.id)
                onSaved(saved)
                dismiss()
            } else if let conflict = iconStore.conflictRecord(serverID: stamp.serverID, subscriptionID: saved.id) {
                iconSyncErrorMessage = "订阅已保存，图标存在版本冲突"
                iconConflictError = IconConflictError(message: conflict.message, serverState: conflict.serverState)
            } else if summary.failed > 0 {
                iconSyncErrorMessage = "订阅已保存，图标仍待同步，可稍后自动重试"
            }
        }
    }

    @ViewBuilder
    private var calendarSection: some View {
        CalendarPeriodSection(
            subscriptionMode: $draft.subscriptionMode,
            expiryAction: $draft.expiryAction,
            periodValueText: $draft.periodValueText,
            periodUnit: $draft.periodUnit,
            useLunar: $draft.useLunar,
            endOfMonth: $draft.endOfMonth,
            startDateString: $draft.startDateString,
            expiryDateString: $draft.expiryDateString,
            chooseStart: { tool = .startDate },
            chooseExpiry: { tool = .expiryDate }
        )
        .onChange(of: draft.subscriptionMode) { prev, next in
            handleModeChange(from: prev, to: next)
        }
    }

    private func handleModeChange(from prev: String, to next: String) {
        if next == "once" {
            draft.autoRenew = false
            draft.useLunar = false
            draft.endOfMonth = false
            draft.rules.removeAll { $0.type == "after_expiry" }
            if prev != "once" {
                let isEditExistingNonOnce = mode == .edit && editingSubscription?.subscriptionMode != "once"
                draft.expiryAction = isEditExistingNonOnce ? "keep" : (draft.expiryAction ?? "delete")
                draft.deleteConfirmed = false
            }
            if draft.expiryDateString.isEmpty {
                draft.expiryDateString = CalendarDay.formatYYYYMMDD(referenceNow.addingTimeInterval(30 * 86_400), timezone: timezone)
            }
        } else if next == "lifetime" {
            draft.autoRenew = false
            draft.useLunar = false
            draft.endOfMonth = false
            draft.expiryAction = nil
            draft.deleteConfirmed = false
        } else {
            draft.expiryAction = nil
            draft.deleteConfirmed = false
            if draft.expiryDateString.isEmpty {
                draft.expiryDateString = CalendarDay.formatYYYYMMDD(Date().addingTimeInterval(30 * 86_400), timezone: timezone)
            }
        }
    }

    @ViewBuilder
    private var reminderRulesSection: some View {
        Section {
            if draft.rules.isEmpty {
                Text("暂未设置自定义提醒规则")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(draft.rules) { rule in
                    HStack {
                        Text(rule.summaryText)
                            .font(.subheadline)
                        Spacer()
                        Text(rule.isEnabled ? "已启用" : "已关闭")
                            .font(.caption)
                            .foregroundStyle(rule.isEnabled ? .green : .secondary)
                    }
                }
            }
            Button {
                tool = .rules
            } label: {
                Label("管理提醒规则", systemImage: "bell.badge")
            }
            .accessibilityIdentifier("editor_manage_rules_button")
        } header: {
            Text(mode == .clone ? "已随克隆生成的提醒规则" : "提醒规则")
        } footer: {
            Text(mode == .clone ? "克隆规则已生成新 ID 并清除确认状态，完整保留启停开关。此处仅修改草稿。" : "此处修改仅影响表单草稿，随订阅保存一同提交。")
        }
    }

    @ViewBuilder
    private var advancedSection: some View {
        Section("高级") {
            if draft.subscriptionMode != "once" && draft.subscriptionMode != "lifetime" {
                Toggle("自动续订", isOn: $draft.autoRenew)
                    .accessibilityIdentifier("editor_autorenew_toggle")
            }
            Toggle("启用状态", isOn: $draft.isActive)
                .accessibilityIdentifier("editor_active_toggle")
            VStack(alignment: .leading, spacing: 4) {
                Text("备注")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $draft.notes)
                    .frame(minHeight: 72)
                    .accessibilityIdentifier("editor_notes_field")
            }
        }
    }

    private func verifyReadBack() {
        Task {
            let outcome = await saveGuard.verifyByReadBack(
                stamp: stamp,
                coordinator: coordinator
            )
            guardState = outcome
            if case .committed(let saved) = outcome {
                if let stamp { icon.save(stamp.serverID, saved.id) }
                onSaved(saved)
                dismiss()
            }
        }
    }
}
