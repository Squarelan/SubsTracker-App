import SwiftUI
import SubsTrackerCore
import SubsTrackerShared

struct AboutView: View {
    @Environment(\.workspaceLayoutMetrics) private var layoutMetrics
    @ObservedObject var deps: AppDependencies
    let serverVersion: String?

    @State private var isChecking = false
    @State private var updateInfo: AppUpdateInfo?
    @State private var checkError: String?

    var body: some View {
        Form {
            Section("当前版本") {
                LabeledRow(title: "客户端版本", value: "v\(AppIdentity.current.marketingVersion)")
                LabeledRow(title: "构建号", value: AppIdentity.current.buildNumber)
                LabeledRow(title: "应用标识", value: AppIdentity.current.bundleIdentifier)
                if let serverVersion, !serverVersion.isEmpty {
                    LabeledRow(title: "服务端版本", value: serverVersion)
                }
            }

            Section {
                Button {
                    Task { await checkUpdate() }
                } label: {
                    HStack {
                        if isChecking {
                            ProgressView()
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        Text(isChecking ? "正在检查更新…" : "检查更新")
                    }
                }
                .disabled(isChecking)
                .accessibilityIdentifier("about_check_update_button")

                if let checkError {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(checkError, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                        Button("重试") {
                            Task { await checkUpdate() }
                        }
                        .font(.footnote.weight(.medium))
                    }
                }

                if let info = updateInfo {
                    if info.hasUpdate {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("发现新版本 v\(info.latestVersion)", systemImage: "sparkles")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.orange)
                                .accessibilityIdentifier("about_update_available_label")

                            if !info.releaseNotes.isEmpty {
                                Text(info.releaseNotes)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            if let ipa = info.recommendedIOSAsset {
                                LabeledRow(title: "iOS 安装包", value: ipa.formattedSize.isEmpty ? ipa.name : "\(ipa.name) (\(ipa.formattedSize))")
                                    .font(.caption)
                            }

                            if let url = URL(string: info.releaseURL) {
                                Link(destination: url) {
                                    Label("前往官方 Releases 下载（iOS）", systemImage: "arrow.up.right.square")
                                }
                                .font(.footnote.weight(.medium))
                            }
                        }
                        .padding(.vertical, 2)
                    } else {
                        Label("当前已是最新版本（v\(info.latestVersion)）", systemImage: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(.green)
                            .accessibilityIdentifier("about_up_to_date_label")
                    }
                }
            } header: {
                Text("版本更新")
            } footer: {
                Text("iOS 版本仅提供未签名 .ipa 构建产物，需自行签名或通过自签工具安装；不支持应用内直接下载或安装。")
            }

            Section("官方资源") {
                if let url = URL(string: AppUpdateChecker.releasesPageURLString) {
                    Link(destination: url) {
                        Label("GitHub Releases 页面", systemImage: "safari")
                    }
                    .accessibilityIdentifier("about_releases_link")
                }
            }
        }
        .centeredAdaptiveMaxWidth(layoutMetrics.editorFormMaxWidth)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("版本与更新")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func checkUpdate() async {
        isChecking = true
        checkError = nil
        defer { isChecking = false }
        do {
            let info = try await AppUpdateChecker.fetchLatest(
                endpointURL: deps.updateEndpointURL,
                currentVersion: AppIdentity.current.marketingVersion,
                session: deps.urlSession
            )
            updateInfo = info
        } catch {
            checkError = error.localizedDescription
        }
    }
}
