import SwiftUI
import SubsTrackerCore

struct ChannelEditor: View {
    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics
    let descriptor: ChannelDescriptor
    let coordinator: SessionCoordinator
    let initialConfig: SafeConfig
    let stamp: SessionStamp
    let onSaved: (SafeConfig) -> Void
    var onDirtyChanged: ((Bool) -> Void)? = nil

    @State private var textValues: [String: String] = [:]
    @State private var boolValues: [String: Bool] = [:]
    @State private var secretInputs: [String: String] = [:]
    @State private var clearedSecrets = Set<String>()
    @State private var initialSnapshot: String = ""

    @State private var isSaving = false
    @State private var isTesting = false
    @State private var showTestConfirm = false
    @State private var feedback: String?
    @State private var errorMessage: String?

    private var currentSnapshot: String {
        let textSig = textValues.keys.sorted().map { "\($0)=\(textValues[$0] ?? "")" }.joined(separator: ";")
        let boolSig = boolValues.keys.sorted().map { "\($0)=\(boolValues[$0] ?? false)" }.joined(separator: ";")
        let secSig = secretInputs.keys.sorted().map { "\($0)=\(!(secretInputs[$0] ?? "").isEmpty)" }.joined(separator: ";")
        let clrSig = clearedSecrets.sorted().joined(separator: ",")
        return "\(textSig)|\(boolSig)|\(secSig)|\(clrSig)"
    }

    private var isDirty: Bool {
        !initialSnapshot.isEmpty && currentSnapshot != initialSnapshot
    }

    private var secretStates: [String: SecretDraftState] {
        var states: [String: SecretDraftState] = [:]
        for key in descriptor.secretKeys {
            if clearedSecrets.contains(key) {
                states[key] = .clear
            } else if let input = secretInputs[key], !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                states[key] = .replace(input)
            } else {
                states[key] = .unchanged
            }
        }
        return states
    }

    private var draftSecretValues: [String] {
        Array(secretInputs.values)
    }

    var body: some View {
        Form {
            if let feedback {
                Section {
                    Label(feedback, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                        .accessibilityIdentifier("channel_feedback_banner")
                }
            }
            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("channel_error_banner")
                }
            }

            Section {
                ForEach(descriptor.fields) { field in
                    fieldControl(field)
                }
            } header: {
                Text("\(descriptor.title) 配置项")
            } footer: {
                Text("密钥字段不会回显明文；留空保持不变，点「清除」将在保存后移除服务端密钥。")
            }

            Section {
                Button {
                    showTestConfirm = true
                } label: {
                    HStack {
                        if isTesting { ProgressView() }
                        Label("测试发送（仅用当前草稿）", systemImage: "paperplane.circle")
                    }
                }
                .disabled(isTesting || isSaving)
                .accessibilityIdentifier("channel_test_button")

                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        Spacer()
                        if isSaving {
                            ProgressView()
                        } else {
                            Text("保存渠道配置")
                                .fontWeight(.semibold)
                        }
                        Spacer()
                    }
                }
                .disabled(isSaving || isTesting)
                .accessibilityIdentifier("channel_save_button")
            } footer: {
                Text("测试发送会真实发出一条测试消息，不会持久化草稿，也不会清除服务端已有密钥。")
            }
        }
        .centeredAdaptiveMaxWidth(layoutMetrics.editorFormMaxWidth)
        .background(Color(.systemGroupedBackground))
        .navigationTitle(descriptor.title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: hydrateDraft)
        .onChange(of: currentSnapshot) { _, _ in
            onDirtyChanged?(isDirty)
        }
        .onDisappear {
            secretInputs.removeAll()
            onDirtyChanged?(false)
        }
        .alert("发送真实测试通知？", isPresented: $showTestConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认发送") {
                Task { await sendTest() }
            }
        } message: {
            Text("将向「\(descriptor.title)」真实发送一条测试消息，仅携带当前页面填写的草稿覆盖项，不会保存或清除密钥。")
        }
    }

    @ViewBuilder
    private func fieldControl(_ field: ChannelFieldDescriptor) -> some View {
        switch field.kind {
        case .secret:
            let configured = initialConfig.isSecretConfigured(field.key)
            let isCleared = clearedSecrets.contains(field.key)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(field.title)
                        .font(.subheadline)
                    Spacer()
                    Text(isCleared ? "待清除" : (configured ? "已配置" : "未配置"))
                        .font(.caption)
                        .foregroundStyle(isCleared ? .red : (configured ? .green : .secondary))
                }
                if isCleared {
                    HStack {
                        Text("保存后将清除服务端已有值")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("撤销清除") {
                            clearedSecrets.remove(field.key)
                        }
                        .font(.caption.weight(.medium))
                        .accessibilityIdentifier("channel_undo_clear_\(field.key)")
                    }
                } else {
                    HStack {
                        SecureField(
                            configured ? "已配置，留空保持不变" : "请输入\(field.title)",
                            text: Binding(
                                get: { secretInputs[field.key] ?? "" },
                                set: { secretInputs[field.key] = $0 }
                            )
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("channel_field_\(field.key)")

                        if configured {
                            Button("清除", role: .destructive) {
                                secretInputs[field.key] = ""
                                clearedSecrets.insert(field.key)
                            }
                            .font(.caption)
                            .accessibilityIdentifier("channel_clear_\(field.key)")
                        }
                    }
                }
            }
            .padding(.vertical, 2)

        case .text:
            VStack(alignment: .leading, spacing: 4) {
                Text(field.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField(
                    field.defaultValue.isEmpty ? field.title : field.defaultValue,
                    text: Binding(
                        get: { textValues[field.key] ?? "" },
                        set: { textValues[field.key] = $0 }
                    )
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .accessibilityIdentifier("channel_field_\(field.key)")
            }

        case .select:
            Picker(field.title, selection: Binding(
                get: { textValues[field.key] ?? field.defaultValue },
                set: { textValues[field.key] = $0 }
            )) {
                ForEach(field.options, id: \.self) { opt in
                    Text(opt).tag(opt)
                }
            }
            .accessibilityIdentifier("channel_field_\(field.key)")

        case .boolSwitch:
            Toggle(field.title, isOn: Binding(
                get: { boolValues[field.key] ?? field.boolDefault },
                set: { boolValues[field.key] = $0 }
            ))
            .accessibilityIdentifier("channel_field_\(field.key)")

        case .multiline:
            VStack(alignment: .leading, spacing: 4) {
                Text(field.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: Binding(
                    get: { textValues[field.key] ?? "" },
                    set: { textValues[field.key] = $0 }
                ))
                .font(.footnote.monospaced())
                .frame(minHeight: 88)
                .accessibilityIdentifier("channel_field_\(field.key)")
            }
        }
    }

    private func hydrateDraft() {
        let dict = initialConfig.dictionary
        for field in descriptor.fields {
            switch field.kind {
            case .text, .multiline, .select:
                if let val = dict[field.key] as? String {
                    textValues[field.key] = val.isEmpty ? field.defaultValue : val
                } else {
                    textValues[field.key] = field.defaultValue
                }
            case .boolSwitch:
                if let b = dict[field.key] as? Bool {
                    boolValues[field.key] = b
                } else if let s = dict[field.key] as? String {
                    boolValues[field.key] = (s.lowercased() == "true" || s == "1")
                } else {
                    boolValues[field.key] = field.boolDefault
                }
            case .secret:
                break
            }
        }
        initialSnapshot = currentSnapshot
        onDirtyChanged?(false)
    }

    private func sendTest() async {
        errorMessage = nil
        feedback = nil
        guard await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            errorMessage = "会话已切换，请返回重试"
            return
        }
        let overrides = ChannelSaveBuilder.buildTestOverrides(
            descriptor: descriptor,
            textValues: textValues,
            boolValues: boolValues,
            secretStates: secretStates
        )
        isTesting = true
        defer { isTesting = false }
        do {
            let msg = try await ConfigRepository(client: client).testChannel(
                type: descriptor.id,
                overrides: overrides
            )
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            feedback = ChannelSaveBuilder.redactSecrets(in: msg, secrets: draftSecretValues)
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            errorMessage = ChannelSaveBuilder.redactSecrets(
                in: "测试失败：\(error.localizedDescription)",
                secrets: draftSecretValues
            )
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
        let payload = ChannelSaveBuilder.buildSavePayload(
            descriptor: descriptor,
            textValues: textValues,
            boolValues: boolValues,
            secretStates: secretStates
        )
        isSaving = true
        defer { isSaving = false }
        do {
            let result = try await ConfigRepository(client: client).updateConfig(payload)
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            secretInputs.removeAll()
            clearedSecrets.removeAll()
            initialSnapshot = currentSnapshot
            onDirtyChanged?(false)
            onSaved(result.config)
            feedback = "渠道配置已保存"
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            errorMessage = ChannelSaveBuilder.redactSecrets(
                in: "保存失败：\(error.localizedDescription)",
                secrets: draftSecretValues
            )
        }
    }
}
