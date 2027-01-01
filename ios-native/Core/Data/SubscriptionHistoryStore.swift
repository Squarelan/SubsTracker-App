import Foundation
import Combine

@MainActor
public final class SubscriptionHistoryStore: ObservableObject {
    @Published public private(set) var items: [SubscriptionHistoryItem] = []
    @Published public private(set) var nextCursor: String?
    @Published public private(set) var isLoading = false
    @Published public private(set) var isLoadingMore = false
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var restoringIDs: Set<String> = []
    @Published public private(set) var activeState: String = "archived"
    @Published public private(set) var activeQuery: String = ""

    private var loadSeq = 0
    private var pendingMutationIDs: [String: String] = [:]

    public init() {}

    public func load(
        state: String,
        query: String = "",
        stamp: SessionStamp?,
        coordinator: SessionCoordinator
    ) {
        let normalized = state == "trashed" ? "trashed" : "archived"
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        activeState = normalized
        activeQuery = trimmedQuery
        guard let stamp else { return }
        loadSeq += 1
        let seq = loadSeq
        isLoading = true
        isLoadingMore = false
        errorMessage = nil
        nextCursor = nil

        Task {
            guard await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                if seq == loadSeq { isLoading = false }
                return
            }
            do {
                let page = try await SubscriptionRepository(client: client).listHistory(
                    state: normalized,
                    cursor: nil,
                    query: trimmedQuery.isEmpty ? nil : trimmedQuery
                )
                guard seq == loadSeq, await coordinator.isCurrent(stamp: stamp) else { return }
                self.items = page.items
                self.nextCursor = page.nextCursor
                self.isLoading = false
            } catch {
                guard seq == loadSeq, await coordinator.isCurrent(stamp: stamp) else { return }
                self.errorMessage = error.localizedDescription
                self.isLoading = false
            }
        }
    }

    public func loadMore(
        stamp: SessionStamp?,
        coordinator: SessionCoordinator
    ) {
        guard let stamp, let cursor = nextCursor, !cursor.isEmpty, !isLoading, !isLoadingMore else {
            return
        }
        let seq = loadSeq
        let state = activeState
        let query = activeQuery
        isLoadingMore = true

        Task {
            guard await coordinator.isCurrent(stamp: stamp),
                  let client = await coordinator.currentClient() else {
                if seq == loadSeq { isLoadingMore = false }
                return
            }
            do {
                let page = try await SubscriptionRepository(client: client).listHistory(
                    state: state,
                    cursor: cursor,
                    query: query.isEmpty ? nil : query
                )
                guard seq == loadSeq, await coordinator.isCurrent(stamp: stamp) else { return }
                let existingIDs = Set(self.items.map(\.id))
                let uniqueNew = page.items.filter { !existingIDs.contains($0.id) }
                self.items.append(contentsOf: uniqueNew)
                self.nextCursor = page.nextCursor
                self.isLoadingMore = false
            } catch {
                guard seq == loadSeq, await coordinator.isCurrent(stamp: stamp) else { return }
                self.errorMessage = error.localizedDescription
                self.isLoadingMore = false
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

        let mutationKey = "\(stamp.serverID)::\(item.id)"
        let mutationID = pendingMutationIDs[mutationKey] ?? UUID().uuidString.lowercased()
        pendingMutationIDs[mutationKey] = mutationID

        do {
            let restored = try await SubscriptionRepository(client: client).restore(
                id: item.id,
                expectedRevision: item.revision,
                mutationID: mutationID
            )
            guard await coordinator.isCurrent(stamp: stamp) else {
                return .failure(APIError(message: "会话已切换"))
            }
            pendingMutationIDs.removeValue(forKey: mutationKey)
            items.removeAll { $0.id == item.id }
            return .success(restored)
        } catch {
            if let apiErr = error as? APIError, apiErr.statusCode == 409 || apiErr.statusCode == 410 {
                pendingMutationIDs.removeValue(forKey: mutationKey)
            }
            return .failure(error)
        }
    }
}
