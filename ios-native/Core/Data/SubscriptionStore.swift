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

        Task { @MainActor [weak self] in
            guard let client = await coordinator.currentClient(),
                  client.currentStamp == stamp else {
                if self?.detailSeq == dSeq {
                    self?.isLoadingDetail = false
                    self?.isLoadingRules = false
                }
                return
            }
            let repo = SubscriptionRepository(client: client)

            async let detailOutcome: Result<Subscription, Error> = {
                do {
                    return .success(try await repo.getByID(id))
                } catch {
                    return .failure(error)
                }
            }()

            async let rulesOutcome: Result<[ReminderRule], Error> = {
                do {
                    return .success(try await repo.getReminders(subID: id))
                } catch {
                    return .failure(error)
                }
            }()

            let (dRes, rRes) = await (detailOutcome, rulesOutcome)
            guard await coordinator.isCurrent(stamp: stamp),
                  let self,
                  self.activeID == id,
                  self.activeStamp == stamp else { return }

            if self.detailSeq == dSeq {
                switch dRes {
                case .success(let fetched):
                    self.subscription = fetched
                    self.isNotFound = false
                case .failure(let err):
                    if let apiError = err as? APIError {
                        self.isNotFound = apiError.isNotFound
                        self.errorMessage = apiError.message
                    } else {
                        self.errorMessage = err.localizedDescription
                    }
                }
                self.isLoadingDetail = false
            }

            if self.rulesSeq == rSeq {
                switch rRes {
                case .success(let fetchedRules):
                    self.rules = fetchedRules
                case .failure(let err):
                    self.rulesErrorMessage = err.localizedDescription
                }
                self.isLoadingRules = false
            }
        }
    }
}
