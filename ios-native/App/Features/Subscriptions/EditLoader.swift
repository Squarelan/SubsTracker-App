import SwiftUI
import SubsTrackerCore

/// S05: Always fetches the latest subscription by ID before presenting SubscriptionEditor.
/// Never falls back to blank create mode when loading fails or the item returns 404.
struct EditLoader: View {
    @Environment(\.dismiss) private var dismiss

    let subscriptionID: String
    let timezone: String
    let stamp: SessionStamp?
    let coordinator: SessionCoordinator
    let bootstrapStore: BootstrapStore
    var unknownWriteTracker: PendingUnknownWriteTracker? = nil
    let nowProvider: @Sendable () -> Date
    let onSaved: (Subscription) -> Void

    @State private var loadedSubscription: Subscription?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let sub = loadedSubscription {
                SubscriptionEditor(
                    editingSubscription: sub,
                    timezone: timezone,
                    stamp: stamp,
                    coordinator: coordinator,
                    bootstrapStore: bootstrapStore,
                    unknownWriteTracker: unknownWriteTracker,
                    now: nowProvider(),
                    onSaved: onSaved
                )
            } else {
                loadingShell
            }
        }
        .task {
            if loadedSubscription == nil { await loadLatest() }
        }
    }

    @ViewBuilder
    private var loadingShell: some View {
        let content = Group {
            if isLoading {
                ProgressView("正在加载最新订阅…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                EmptyStateView(
                    systemImage: "exclamationmark.triangle",
                    title: "无法加载订阅",
                    description: errorMessage ?? "该订阅可能已被删除或网络不可用。",
                    actionTitle: "重试",
                    action: {
                        Task { await loadLatest() }
                    }
                )
            }
        }
        .navigationTitle("编辑订阅")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button { dismiss() } label: {
                    ActionGlyph(symbol: "xmark")
                }
                .accessibilityLabel("关闭")
            }
        }

        NavigationStack { content }
    }

    private func loadLatest() async {
        isLoading = true
        errorMessage = nil
        guard let stamp,
              await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            isLoading = false
            errorMessage = "当前会话已失效，请重新登录"
            return
        }
        do {
            let sub = try await SubscriptionRepository(client: client).getByID(subscriptionID)
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            loadedSubscription = sub
            isLoading = false
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else { return }
            isLoading = false
            errorMessage = error.localizedDescription
        }
    }
}
