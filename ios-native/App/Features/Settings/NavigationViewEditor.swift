import SwiftUI
import SubsTrackerCore

struct NavigationViewEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics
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
        draft.themeMode != deps.navPrefs.themeMode ||
            draft.palette != deps.navPrefs.palette ||
            draft.tabs != deps.navPrefs.tabs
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
                .background(previewBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            Section {
                ForEach($draft.tabs) { $tab in
                    HStack(spacing: 10) {
                        Image(systemName: icon(for: tab.id))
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
                            Text("固定")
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
                Text("底部导航栏（可拖动排序）")
            } footer: {
                Text("「订阅」与「设置」为必需入口不可隐藏；隐藏后的页面可从订阅页右上角更多菜单访问。标签名限 1–4 个字符。")
            }

            Section("预设组合") {
                Button("保存当前为预设组合") {
                    presetNameDraft = ""
                    showSavePresetAlert = true
                }
                if draft.presets.isEmpty {
                    Text("暂无自定义预设")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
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
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .onDelete { offsets in
                        draft.presets.remove(atOffsets: offsets)
                    }
                }
            }

            Section {
                Button {
                    applyChanges()
                } label: {
                    HStack {
                        Spacer()
                        Text("应用外观与导航")
                            .fontWeight(.semibold)
                        Spacer()
                    }
                }
                .disabled(hasInvalidTitle)
                .accessibilityIdentifier("nav_apply_button")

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
        .centeredAdaptiveMaxWidth(layoutMetrics.editorFormMaxWidth)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("外观与导航")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isDirty)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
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
        if #available(iOS 16.0, *) {
            NavigationStack { savePresetContent }
        } else {
            NavigationView { savePresetContent }.navigationViewStyle(.stack)
        }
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
                Button("取消") { showSavePresetAlert = false }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    draft.saveCurrentAsPreset(name: presetNameDraft)
                    deps.navPrefs.presets = draft.presets
                    feedback = "已保存预设组合"
                    showSavePresetAlert = false
                }
                .disabled(presetNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private var hasInvalidTitle: Bool {
        draft.tabs.contains { NavigationPreferences.validateTabTitle($0.title) != nil }
    }

    private var previewBackground: Color {
        switch draft.themeMode {
        case .light: return Color.white
        case .dark: return Color(white: 0.14)
        case .system: return Color(.secondarySystemGroupedBackground)
        }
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
