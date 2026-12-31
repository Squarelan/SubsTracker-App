import SwiftUI
import SubsTrackerCore

struct NavigationViewEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics
    @Environment(\.colorScheme) private var systemScheme
    @ObservedObject var deps: AppDependencies

    @State private var draft: NavigationPreferences
    @State private var undoStack: [NavigationPreferences] = []
    @State private var showSavePresetAlert = false
    @State private var presetNameDraft = ""
    @State private var showDiscardAlert = false
    @State private var feedback: String?
    @State private var titleError: String?

    init(deps: AppDependencies) {
        self.deps = deps
        _draft = State(initialValue: deps.navPrefs)
    }

    private var isDirty: Bool {
        draft != deps.navPrefs
    }

    var body: some View {
        List {
            if let feedback {
                Section {
                    Label(feedback, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                }
            }
            if let titleError {
                Section {
                    Label(titleError, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }

            Section("主题预览") {
                Picker("外观模式", selection: Binding(
                    get: { draft.themeMode },
                    set: { pushUndo(); draft.themeMode = $0 }
                )) {
                    ForEach(AppThemeMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("nav_theme_mode_picker")

                HStack(spacing: 12) {
                    ForEach(AppPalette.allCases) { palette in
                        let c = palette.color
                        Button {
                            pushUndo()
                            draft.palette = palette
                        } label: {
                            VStack(spacing: 4) {
                                Circle()
                                    .fill(c)
                                    .frame(width: 28, height: 28)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(.primary, lineWidth: draft.palette == palette ? 2.5 : 0)
                                    )
                                Text(palette.title)
                                    .font(.caption2)
                                    .foregroundStyle(.primary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("nav_palette_\(palette.rawValue)")
                    }
                }
                .padding(.vertical, 4)

                // Live preview card
                HStack(spacing: 12) {
                    ForEach(draft.visibleTabs) { tab in
                        VStack(spacing: 3) {
                            Image(systemName: icon(for: tab.id))
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(tab.id == "subscriptions" ? draft.palette.color : .secondary)
                            Text(tab.title)
                                .font(.caption2)
                                .foregroundStyle(tab.id == "subscriptions" ? draft.palette.color : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 8)
                .background(.regularMaterial, in: Capsule())
                .environment(\.colorScheme, draft.themeMode.colorScheme ?? systemScheme)
            }

            Section {
                ForEach($draft.tabs) { $tab in
                    HStack(spacing: 10) {
                        Image(systemName: icon(for: tab.id))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(tab.isVisible ? draft.palette.color : .secondary)
                            .frame(width: 22)

                        TextField("1-4 字", text: Binding(
                            get: { tab.title },
                            set: { next in
                                if let err = NavigationPreferences.validateTabTitle(next) {
                                    titleError = err
                                } else {
                                    titleError = nil
                                }
                                tab.title = next
                            }
                        ))
                        .frame(maxWidth: 96)
                        .accessibilityIdentifier("nav_tab_title_\(tab.id)")

                        Spacer()

                        if tab.isLockedVisible {
                            Image(systemName: "lock.fill").accessibilityLabel("始终显示")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Toggle("显示", isOn: Binding(
                                get: { tab.isVisible },
                                set: { next in
                                    pushUndo()
                                    tab.isVisible = next
                                }
                            ))
                            .labelsHidden()
                            .accessibilityIdentifier("nav_tab_toggle_\(tab.id)")
                        }
                    }
                }
                .onMove { from, to in
                    pushUndo()
                    draft.tabs.move(fromOffsets: from, toOffset: to)
                }
            } header: {
                Text("导航项目")
            } footer: {
                Text("点编辑调整顺序。隐藏的页面可从订阅页的更多菜单打开。")
            }

            Section("预设") {
                Button("存为预设", systemImage: "plus.circle") {
                    presetNameDraft = ""
                    showSavePresetAlert = true
                }
                if !draft.presets.isEmpty {
                    ForEach(draft.presets) { preset in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.name)
                                    .font(.subheadline)
                                Text("\(preset.themeMode.title) · \(preset.palette.title)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("套用") {
                                pushUndo()
                                draft.applyPreset(preset)
                                feedback = "已套用预设「\(preset.name)」，点击「应用」生效"
                            }
                            .nativeAction()
                            .controlSize(.small)
                        }
                    }
                    .onDelete { offsets in
                        draft.presets.remove(atOffsets: offsets)
                    }
                }
            }

            Section {
                Button("撤销上一步") {
                    if let prev = undoStack.popLast() {
                        draft = prev
                        titleError = nil
                    }
                }
                .disabled(undoStack.isEmpty)

                Button("恢复默认", role: .destructive) {
                    pushUndo()
                    draft.themeMode = .system
                    draft.palette = .ocean
                    draft.tabs = NavigationPreferences.defaultTabs
                    titleError = nil
                    feedback = "已恢复默认草稿，点击「应用」生效"
                }
                .accessibilityIdentifier("nav_reset_button")
            }
        }
        .listSectionSpacing(18)
        .centeredAdaptiveMaxWidth(layoutMetrics.editorFormMaxWidth)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("外观与导航")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isDirty)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
            ToolbarItem(placement: .confirmationAction) {
                Button { applyChanges() } label: {
                    ActionGlyph(symbol: "checkmark", prominent: true)
                }
                .accessibilityLabel("应用")
                .nativeAction(prominent: true)
                .disabled(hasInvalidTitle || draft == deps.navPrefs)
                .accessibilityIdentifier("nav_apply_button")
            }
            ToolbarItem(placement: .topBarLeading) {
                if isDirty {
                    Button("返回") {
                        showDiscardAlert = true
                    }
                    .accessibilityIdentifier("nav_dirty_back_button")
                }
            }
        }
        .alert("放弃未应用的更改？", isPresented: $showDiscardAlert) {
            Button("继续编辑", role: .cancel) {}
            Button("放弃更改", role: .destructive) {
                dismiss()
            }
        } message: {
            Text("当前外观或导航栏修改尚未应用。")
        }
        .sheet(isPresented: $showSavePresetAlert) {
            savePresetSheet
        }
    }

    @ViewBuilder
    private var savePresetSheet: some View {
        NavigationStack { savePresetContent }
    }

    private var savePresetContent: some View {
        Form {
            Section("预设名称") {
                TextField("输入预设名称", text: $presetNameDraft)
                    .accessibilityIdentifier("nav_preset_name_field")
            }
        }
        .navigationTitle("保存预设组合")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { showSavePresetAlert = false } label: {
                    ActionGlyph(symbol: "xmark")
                }
                .accessibilityLabel("取消")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    draft.saveCurrentAsPreset(name: presetNameDraft)
                    deps.navPrefs.presets = draft.presets
                    feedback = "已保存预设组合"
                    showSavePresetAlert = false
                } label: {
                    ActionGlyph(symbol: "checkmark", prominent: true)
                }
                .accessibilityLabel("保存")
                .disabled(presetNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .nativeAction(prominent: true)
            }
        }
    }

    private var hasInvalidTitle: Bool {
        draft.tabs.contains { NavigationPreferences.validateTabTitle($0.title) != nil }
    }

    private func pushUndo() {
        undoStack.append(draft)
        if undoStack.count > 20 {
            undoStack.removeFirst()
        }
    }

    private func applyChanges() {
        guard !hasInvalidTitle else {
            titleError = "请确保所有标签名称为 1 至 4 个字符"
            return
        }
        draft.tabs = NavigationPreferences.sanitizedTabs(draft.tabs)
        deps.navPrefs = draft
        undoStack.removeAll()
        titleError = nil
        feedback = "已应用外观与导航设置"
    }

    private func icon(for id: String) -> String {
        TabID(rawValue: id)?.systemImage ?? "square"
    }
}

extension AppPalette {
    var color: Color {
        let c = rgb
        return Color(red: c.red, green: c.green, blue: c.blue)
    }
}

extension AppThemeMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
