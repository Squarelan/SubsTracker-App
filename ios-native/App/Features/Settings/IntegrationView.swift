import SwiftUI
import UIKit
import SubsTrackerCore

struct IntegrationView: View {
    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics
    let coordinator: SessionCoordinator
    let initialConfig: SafeConfig
    let activeProfile: ServerProfile
    let stamp: SessionStamp
    let onConfigUpdated: (SafeConfig) -> Void

    @State private var config: SafeConfig
    @State private var mcpEnabled: Bool
    @State private var mcpTokenDraft = ""
    @State private var clearMCPToken = false
    @State private var apiTokenDraft = ""
    @State private var clearAPIToken = false

    @State private var isSaving = false
    @State private var feedback: String?
    @State private var errorMessage: String?
    @State private var pendingPlaintextCopy: String?

    init(
        coordinator: SessionCoordinator,
        initialConfig: SafeConfig,
        activeProfile: ServerProfile,
        stamp: SessionStamp,
        onConfigUpdated: @escaping (SafeConfig) -> Void
    ) {
        self.coordinator = coordinator
        self.initialConfig = initialConfig
        self.activeProfile = activeProfile
        self.stamp = stamp
        self.onConfigUpdated = onConfigUpdated
        _config = State(initialValue: initialConfig)
        _mcpEnabled = State(initialValue: initialConfig.mcpEnabled)
    }

    private func snippetJSON(includeDraftToken: Bool) -> String {
        let tokenDisplay: String
        if includeDraftToken && !mcpTokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            tokenDisplay = mcpTokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            tokenDisplay = "<YOUR_MCP_TOKEN>"
        }
        return """
        {
          "mcpServers": {
            "substracker": {
              "type": "streamable-http",
              "url": "\(activeProfile.baseUrl)/mcp",
              "headers": {
                "Authorization": "Bearer \(tokenDisplay)"
              }
            }
          }
        }
        """
    }

    private var hasDraftMCPToken: Bool {
        !mcpTokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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

            Section {
                Toggle("启用 MCP 接入", isOn: $mcpEnabled)
                    .accessibilityIdentifier("integration_mcp_toggle")
                secretRow(
                    title: "MCP API Token",
                    configured: config.isSecretConfigured("MCP_API_TOKEN"),
                    draft: $mcpTokenDraft,
                    isCleared: $clearMCPToken,
                    idPrefix: "integration_mcp_token"
                )
            } header: {
                Text("MCP 服务")
            } footer: {
                Text("留空不会覆盖已有令牌，系统无法从「已配置」状态反推明文。")
            }

            Section {
                secretRow(
                    title: "第三方 API Token",
                    configured: config.isSecretConfigured("THIRD_PARTY_API_TOKEN"),
                    draft: $apiTokenDraft,
                    isCleared: $clearAPIToken,
                    idPrefix: "integration_api_token"
                )
            } header: {
                Text("第三方 API")
            }

            Section {
                Text(snippetJSON(includeDraftToken: false))
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    copyToLocalExpiringClipboard(snippetJSON(includeDraftToken: false))
                    feedback = "已复制占位符配置示例（仅限本机剪贴板，120 秒后过期）"
                } label: {
                    Label("复制配置示例（不含明文）", systemImage: "doc.on.doc")
                }
                .accessibilityIdentifier("integration_copy_placeholder_button")

                if hasDraftMCPToken {
                    Button {
                        pendingPlaintextCopy = snippetJSON(includeDraftToken: true)
                    } label: {
                        Label("复制含新令牌的示例", systemImage: "key.fill")
                    }
                    .foregroundStyle(.orange)
                    .accessibilityIdentifier("integration_copy_plaintext_button")
                }
            } header: {
                Text("MCP 配置示例")
            } footer: {
                Text("剪贴板内容仅限本机读取，并在 120 秒后自动过期。")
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
                            Text("保存集成设置")
                                .fontWeight(.semibold)
                        }
                        Spacer()
                    }
                }
                .disabled(isSaving)
                .accessibilityIdentifier("integration_save_button")
            }
        }
        .centeredAdaptiveMaxWidth(layoutMetrics.editorFormMaxWidth)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("MCP 与第三方 API")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear {
            mcpTokenDraft = ""
            apiTokenDraft = ""
        }
        .alert("确认复制含明文令牌的配置？", isPresented: Binding(
            get: { pendingPlaintextCopy != nil },
            set: { if !$0 { pendingPlaintextCopy = nil } }
        )) {
            Button("取消", role: .cancel) {
                pendingPlaintextCopy = nil
            }
            Button("确认复制") {
                if let text = pendingPlaintextCopy {
                    copyToLocalExpiringClipboard(text)
                    feedback = "已复制含明文令牌的配置（仅限本机，120 秒后过期）"
                }
                pendingPlaintextCopy = nil
            }
        } message: {
            Text("该文本包含您刚输入的明文 MCP Token。将仅写入本机剪贴板，并在 120 秒后自动过期。")
        }
    }

    @ViewBuilder
    private func secretRow(
        title: String,
        configured: Bool,
        draft: Binding<String>,
        isCleared: Binding<Bool>,
        idPrefix: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text(isCleared.wrappedValue ? "待清除" : (configured ? "已配置" : "未配置"))
                    .font(.caption)
                    .foregroundStyle(isCleared.wrappedValue ? .red : (configured ? .green : .secondary))
            }
            if isCleared.wrappedValue {
                HStack {
                    Text("保存后将清除服务端已有令牌")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("撤销清除") {
                        isCleared.wrappedValue = false
                    }
                    .font(.caption.weight(.medium))
                }
            } else {
                HStack {
                    SecureField(
                        configured ? "已配置，留空保持不变" : "输入新令牌",
                        text: draft
                    )
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("\(idPrefix)_field")

                    if configured {
                        Button("清除", role: .destructive) {
                            draft.wrappedValue = ""
                            isCleared.wrappedValue = true
                        }
                        .font(.caption)
                        .accessibilityIdentifier("\(idPrefix)_clear_button")
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func copyToLocalExpiringClipboard(_ text: String) {
        UIPasteboard.general.setItems(
            [["public.utf8-plain-text": text]],
            options: [
                .localOnly: true,
                .expirationDate: Date().addingTimeInterval(120)
            ]
        )
    }

    private func save() async {
        errorMessage = nil
        feedback = nil
        guard await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            errorMessage = "会话已切换，请返回重试"
            return
        }

        var patch: [String: Any] = ["MCP_ENABLED": mcpEnabled]
        var clearFields: [String] = []

        if clearMCPToken {
            clearFields.append("MCP_API_TOKEN")
        } else {
            let trimmed = mcpTokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { patch["MCP_API_TOKEN"] = trimmed }
        }

        if clearAPIToken {
            clearFields.append("THIRD_PARTY_API_TOKEN")
        } else {
            let trimmed = apiTokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { patch["THIRD_PARTY_API_TOKEN"] = trimmed }
        }

        if !clearFields.isEmpty {
            patch["CLEAR_SECRET_FIELDS"] = clearFields
        }

        isSaving = true
        defer { isSaving = false }
        do {
            let result = try await ConfigRepository(client: client).updateConfig(patch)
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            config = result.config
            mcpTokenDraft = ""
            apiTokenDraft = ""
            clearMCPToken = false
            clearAPIToken = false
            onConfigUpdated(result.config)
            feedback = "集成设置已保存"
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            errorMessage = ChannelSaveBuilder.redactSecrets(
                in: "保存失败：\(error.localizedDescription)",
                secrets: [mcpTokenDraft, apiTokenDraft]
            )
        }
    }
}
