import Foundation

@MainActor
public final class SubscriptionStore: ObservableObject {
    @Published public private(set) var subscription: Subscription?
    @Published public private(set) var rules: [ReminderRule]?
    @Published public private(set) var isLoadingDetail = false
    @Published public private(set) var isLoadingRules = false
    @Published public private(set) var isNotFound = false
    @Published public private(set) var errorMessage: String?
    @Published public private(set) var rulesErrorMessage: String?

    private var activeID: String?
    private var activeStamp: SessionStamp?
    private var detailSeq = 0
    private var rulesSeq = 0

    public init() {}

    public func load(
        id: String,
        fallback: Subscription?,
        stamp: SessionStamp?,
        coordinator: SessionCoordinator
    ) {
        if activeID != id || activeStamp != stamp {
            detailSeq += 1
            rulesSeq += 1
            activeID = id
            activeStamp = stamp
            subscription = fallback
            rules = nil
            isNotFound = false
            errorMessage = nil
            rulesErrorMessage = nil
        }
        guard let stamp else { return }

        let dSeq = detailSeq
        let rSeq = rulesSeq
        isLoadingDetail = true
        isLoadingRules = true
        errorMessage = nil
        rulesErrorMessage = nil

        Task { [weak self] in
            guard let client = await coordinator.currentClient(),
                  client.currentStamp == stamp else {
                await MainActor.run { [weak self] in
                    if self?.detailSeq == dSeq {
                        self?.isLoadingDetail = false
                        self?.isLoadingRules = false
                    }
                }
                return
            }
            let repo = SubscriptionRepository(client: client)

            async let detailTask: Void = { [weak self] in
                do {
                    let fetched = try await repo.getByID(id)
                    guard await coordinator.isCurrent(stamp: stamp),
                          let self,
                          self.activeID == id,
                          self.activeStamp == stamp,
                          self.detailSeq == dSeq else { return }
                    self.subscription = fetched
                    self.isNotFound = false
                    self.isLoadingDetail = false
                } catch let apiError as APIError {
                    guard await coordinator.isCurrent(stamp: stamp),
                          let self,
                          self.activeID == id,
                          self.activeStamp == stamp,
                          self.detailSeq == dSeq else { return }
                    self.isNotFound = apiError.isNotFound
                    self.errorMessage = apiError.message
                    self.isLoadingDetail = false
                } catch {
                    guard await coordinator.isCurrent(stamp: stamp),
                          let self,
                          self.activeID == id,
                          self.activeStamp == stamp,
                          self.detailSeq == dSeq else { return }
                    self.errorMessage = error.localizedDescription
                    self.isLoadingDetail = false
                }
            }()

            async let rulesTask: Void = { [weak self] in
                do {
                    let fetchedRules = try await repo.getReminders(subID: id)
                    guard await coordinator.isCurrent(stamp: stamp),
                          let self,
                          self.activeID == id,
                          self.activeStamp == stamp,
                          self.rulesSeq == rSeq else { return }
                    self.rules = fetchedRules
                    self.isLoadingRules = false
                } catch {
                    guard await coordinator.isCurrent(stamp: stamp),
                          let self,
                          self.activeID == id,
                          self.activeStamp == stamp,
                          self.rulesSeq == rSeq else { return }
                    self.rulesErrorMessage = error.localizedDescription
                    self.isLoadingRules = false
                }
            }()

            _ = await (detailTask, rulesTask)
        }
    }
}
