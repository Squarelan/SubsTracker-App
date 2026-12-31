import SwiftUI
import UIKit
import UniformTypeIdentifiers
import SubsTrackerCore

struct BackupView: View {
    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics
    let coordinator: SessionCoordinator
    @ObservedObject var bootstrapStore: BootstrapStore
    let snapshotStore: SnapshotStore
    let activeProfile: ServerProfile
    let stamp: SessionStamp
    let nowProvider: @Sendable () -> Date

    @State private var includeSecretsOnExport = false
    @State private var showExportSecretsWarning = false
    @State private var isExporting = false
    @State private var exportedJSON: String?

    @State private var showingFileImporter = false
    @State private var showingPasteSheet = false
    @State private var pasteDraft = ""
    @State private var preflight: BackupPreflightResult?

    @State private var restoreMode = "merge"
    @State private var restoreIncludeSecrets = false
    @State private var pendingReplaceConfirm = false
    @State private var pendingSecretsConfirm = false
    @State private var isRestoring = false
    @State private var restoreResult: RestoreResult?

    @State private var feedback: String?
    @State private var errorMessage: String?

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
                Toggle("导出包含敏感密钥", isOn: Binding(
                    get: { includeSecretsOnExport },
                    set: { next in
                        if next {
                            showExportSecretsWarning = true
                        } else {
                            includeSecretsOnExport = false
                        }
                    }
                ))
                .accessibilityIdentifier("backup_export_secrets_toggle")

                Button {
                    Task { await exportBackup() }
                } label: {
                    HStack {
                        if isExporting { ProgressView() }
                        Label("导出备份 JSON", systemImage: "square.and.arrow.up")
                    }
                }
                .disabled(isExporting)
                .accessibilityIdentifier("backup_export_button")

                if let exportedJSON {
                    HStack {
                        Button("复制备份 JSON") {
                            if includeSecretsOnExport {
                                UIPasteboard.general.setItems(
                                    [["public.utf8-plain-text": exportedJSON]],
                                    options: [
                                        .localOnly: true,
                                        .expirationDate: Date().addingTimeInterval(120)
                                    ]
                                )
                                feedback = "已复制含密钥备份（仅限本机，120 秒后过期）"
                            } else {
                                UIPasteboard.general.string = exportedJSON
                                feedback = "已复制备份 JSON（不含密钥）"
                            }
                        }
                        Spacer()
                        Text("\(exportedJSON.utf8.count) 字节")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("导出（目标：\(activeProfile.name)）")
            } footer: {
                Text("默认不包含任何密钥与令牌。")
            }

            Section {
                Button {
                    showingFileImporter = true
                } label: {
                    Label("选择本地备份文件（.json）", systemImage: "doc.badge.plus")
                }
                .accessibilityIdentifier("backup_import_file_button")

                Button {
                    showingPasteSheet = true
                } label: {
                    Label("粘贴 JSON 进行预检", systemImage: "doc.on.clipboard")
                }
                .accessibilityIdentifier("backup_paste_button")
            } header: {
                Text("导入预检（上限 5 MB）")
            } footer: {
                Text("导入前将先在本地校验大小（不超过 5 MB）、编码和结构，无效或超限不会发送到服务端。")
            }

            if let pf = preflight {
                Section("预检结果") {
                    LabeledRow(title: "目标实例", value: pf.serverName)
                    LabeledRow(title: "来源文件", value: pf.fileName)
                    LabeledRow(title: "大小", value: "\(pf.byteLength) 字节")

                    if pf.ok {
                        LabeledRow(title: "订阅数", value: "\(pf.subscriptionCount)")
                        LabeledRow(title: "提醒规则", value: "\(pf.ruleCount)")
                        LabeledRow(title: "分类数", value: "\(pf.categoryCount)")
                        LabeledRow(title: "含配置 / 密钥", value: "\(pf.hasConfig ? "含配置" : "无配置") · \(pf.hasSecrets ? "含密钥" : "无密钥")")

                        Picker("恢复模式", selection: $restoreMode) {
                            Text("合并（默认）").tag("merge")
                            Text("覆盖（替换现有数据）").tag("replace")
                        }
                        .accessibilityIdentifier("backup_restore_mode_picker")

                        if pf.hasSecrets {
                            Toggle("同时恢复密钥", isOn: $restoreIncludeSecrets)
                                .accessibilityIdentifier("backup_restore_secrets_toggle")
                        }

                        Button(role: restoreMode == "replace" ? .destructive : nil) {
                            beginRestore()
                        } label: {
                            HStack {
                                Spacer()
                                if isRestoring {
                                    ProgressView()
                                } else {
                                    Text(restoreMode == "replace" ? "覆盖恢复到「\(pf.serverName)」" : "合并恢复到「\(pf.serverName)」")
                                        .fontWeight(.semibold)
                                }
                                Spacer()
                            }
                        }
                        .disabled(isRestoring)
                        .accessibilityIdentifier("backup_restore_confirm_button")
                    } else {
                        Label(pf.error ?? "预检失败", systemImage: "xmark.octagon.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }

            if let restoreResult {
                Section("恢复结果") {
                    Label(restoreResult.message, systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    LabeledRow(title: "订阅 / 规则 / 分类", value: "\(restoreResult.subscriptions) / \(restoreResult.reminderRules) / \(restoreResult.categories)")
                    LabeledRow(title: "配置 / 密钥", value: "\(restoreResult.configRestored ? "已恢复" : "跳过") · \(restoreResult.secretsApplied ? "已应用" : "未应用")")
                    if !restoreResult.failedItems.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("失败项（\(restoreResult.failedItems.count)）")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                            ForEach(restoreResult.failedItems, id: \.self) { item in
                                Text("• \(item)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .centeredAdaptiveMaxWidth(layoutMetrics.editorFormMaxWidth)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("备份与恢复")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: stamp) { _, _ in
            preflight = nil
            exportedJSON = nil
            pendingReplaceConfirm = false
            pendingSecretsConfirm = false
        }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            handleFileImport(result)
        }
        .sheet(isPresented: $showingPasteSheet) {
            pasteImportSheet
        }
        .alert("警告：导出将包含敏感密钥", isPresented: $showExportSecretsWarning) {
            Button("取消", role: .cancel) {
                includeSecretsOnExport = false
            }
            Button("确认包含密钥", role: .destructive) {
                includeSecretsOnExport = true
            }
        } message: {
            Text("导出的 JSON 文件将包含通知渠道密钥和令牌。请妥善保管，切勿上传至公开仓库或聊天群。")
        }
        .alert("确认覆盖恢复？", isPresented: $pendingReplaceConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认覆盖", role: .destructive) {
                if restoreIncludeSecrets && preflight?.hasSecrets == true {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        pendingSecretsConfirm = true
                    }
                } else {
                    Task { await executeRestore() }
                }
            }
        } message: {
            Text("覆盖模式将替换「\(activeProfile.name)」上的现有订阅与配置，操作不可撤销。")
        }
        .alert("确认恢复敏感密钥？", isPresented: $pendingSecretsConfirm) {
            Button("取消", role: .cancel) {}
            Button("确认恢复密钥", role: .destructive) {
                Task { await executeRestore() }
            }
        } message: {
            Text("将使用备份文件中的密钥覆盖当前实例对应渠道与集成令牌。")
        }
    }

    @ViewBuilder
    private var pasteImportSheet: some View {
        NavigationStack { pasteImportContent }
    }

    private var pasteImportContent: some View {
        Form {
            Section("粘贴备份 JSON") {
                TextEditor(text: $pasteDraft)
                    .font(.caption.monospaced())
                    .frame(minHeight: 220)
                    .accessibilityIdentifier("backup_paste_editor")
            }
        }
        .navigationTitle("粘贴备份 JSON")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { showingPasteSheet = false } label: {
                    ActionGlyph(symbol: "xmark")
                }
                .accessibilityLabel("取消")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("预检") {
                    let bytes = Data(pasteDraft.utf8)
                    preflight = BackupPreflight.validate(
                        bytes: bytes,
                        fileName: "pasted-backup.json",
                        serverID: activeProfile.id,
                        serverName: activeProfile.name
                    )
                    restoreResult = nil
                    restoreIncludeSecrets = false
                    pasteDraft = ""
                    showingPasteSheet = false
                }
                .accessibilityIdentifier("backup_paste_validate_button")
                .nativeAction(prominent: true)
            }
        }
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        errorMessage = nil
        restoreResult = nil
        switch result {
        case .failure(let err):
            errorMessage = "读取文件失败：\(err.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let values = try url.resourceValues(forKeys: [.fileSizeKey])
                if let fileSize = values.fileSize, fileSize > BackupPreflight.maxImportBytes {
                    preflight = BackupPreflight.validate(
                        bytes: Data(),
                        fileName: url.lastPathComponent,
                        serverID: activeProfile.id,
                        serverName: activeProfile.name
                    )
                    errorMessage = "文件大小超过 5MB 上限，已阻止加载"
                    return
                }
                let data = try Data(contentsOf: url)
                preflight = BackupPreflight.validate(
                    bytes: data,
                    fileName: url.lastPathComponent,
                    serverID: activeProfile.id,
                    serverName: activeProfile.name
                )
                restoreIncludeSecrets = false
            } catch {
                errorMessage = "读取备份文件失败：\(error.localizedDescription)"
            }
        }
    }

    private func exportBackup() async {
        errorMessage = nil
        feedback = nil
        guard await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            errorMessage = "会话已切换，请返回重试"
            return
        }
        isExporting = true
        defer { isExporting = false }
        do {
            let text = try await ConfigRepository(client: client).exportBackup(includeSecrets: includeSecretsOnExport)
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            exportedJSON = text
            feedback = includeSecretsOnExport ? "已生成含密钥备份" : "已生成安全备份（不含密钥）"
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            errorMessage = "导出失败：\(error.localizedDescription)"
        }
    }

    private func beginRestore() {
        guard let pf = preflight, pf.isValid(for: activeProfile.id) else {
            preflight = nil
            errorMessage = "实例已变更或预检已失效，请重新预检备份文件"
            return
        }
        if restoreMode == "replace" {
            pendingReplaceConfirm = true
        } else if restoreIncludeSecrets && pf.hasSecrets {
            pendingSecretsConfirm = true
        } else {
            Task { await executeRestore() }
        }
    }

    private func executeRestore() async {
        errorMessage = nil
        feedback = nil
        guard let pf = preflight,
              pf.isValid(for: activeProfile.id),
              let jsonData = pf.parsedJSONData else {
            preflight = nil
            errorMessage = "实例已变更，已取消恢复"
            return
        }
        guard await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            preflight = nil
            errorMessage = "会话已切换，已取消恢复"
            return
        }
        isRestoring = true
        defer { isRestoring = false }
        do {
            let res = try await ConfigRepository(client: client).importBackup(
                backupJSONData: jsonData,
                mode: restoreMode,
                includeSecrets: restoreIncludeSecrets && pf.hasSecrets
            )
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            restoreResult = res
            preflight = nil
            restoreIncludeSecrets = false
            await bootstrapStore.invalidateAndRefresh(
                coordinator: coordinator,
                snapshotStore: snapshotStore,
                nowProvider: nowProvider
            )
            feedback = "恢复成功，已刷新当前实例数据"
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            errorMessage = "恢复失败：\(error.localizedDescription)"
        }
    }
}
