import Foundation
import Combine

@MainActor
public final class SubscriptionHistoryStore: ObservableObject {
    @Published public private(set) var items: [SubscriptionHistoryItem] = []
    @Published public private(set) var isLoading = false
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var restoringIDs: Set<String> = []
    @Published public private(set) var activeState: String = "archived"

    private var loadSeq = 0

    public init() {}

    public func load(
        state: String,
        stamp: SessionStamp?,
        coordinator: SessionCoordinator
    ) {
        let normalized = state == "trashed" ? "trashed" : "archived"
        activeState = normalized
        guard let stamp else { return }
        loadSeq += 1
        let seq = loadSeq
        isLoading = true
        errorMessage = nil

        Task {
            guard await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                if seq == loadSeq { isLoading = false }
                return
            }
            do {
                let page = try await SubscriptionRepository(client: client).listHistory(state: normalized)
                guard seq == loadSeq, await coordinator.isCurrent(stamp: stamp) else { return }
                self.items = page.items
                self.isLoading = false
            } catch {
                guard seq == loadSeq, await coordinator.isCurrent(stamp: stamp) else { return }
                self.errorMessage = error.localizedDescription
                self.isLoading = false
            }
        }
    }

    public func restore(
        item: SubscriptionHistoryItem,
        stamp: SessionStamp?,
        coordinator: SessionCoordinator
    ) async -> Result<Subscription, Error> {
        guard let stamp, !restoringIDs.contains(item.id) else {
            return .failure(APIError(message: "正在恢复或会话已失效"))
        }
        guard await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            return .failure(APIError(message: "会话已失效，请重新登录"))
        }
        restoringIDs.insert(item.id)
        defer { restoringIDs.remove(item.id) }

        do {
            let restored = try await SubscriptionRepository(client: client).restore(
                id: item.id,
                expectedRevision: item.revision
            )
            guard await coordinator.isCurrent(stamp: stamp) else {
                return .failure(APIError(message: "会话已切换"))
            }
            items.removeAll { $0.id == item.id }
            return .success(restored)
        } catch {
            return .failure(error)
        }
    }
}
