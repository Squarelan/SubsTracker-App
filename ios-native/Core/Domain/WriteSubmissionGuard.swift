import Foundation

public struct UnknownWriteInfo: Equatable, Sendable {
    public let message: String
    public var isVerifying: Bool
    public var verificationMessage: String?
    public var canRetryAfterConfirm: Bool
    public var requiresManualOverride: Bool

    public init(
        message: String,
        isVerifying: Bool = false,
        verificationMessage: String? = nil,
        canRetryAfterConfirm: Bool = false,
        requiresManualOverride: Bool = true
    ) {
        self.message = message
        self.isVerifying = isVerifying
        self.verificationMessage = verificationMessage
        self.canRetryAfterConfirm = canRetryAfterConfirm
        self.requiresManualOverride = requiresManualOverride
    }
}

public enum WriteOutcomeState: Equatable, Sendable {
    case idle
    case submitting
    case committed(Subscription)
    case failed(String)
    case unknown(UnknownWriteInfo)

    public var isSubmitting: Bool {
        if case .submitting = self { return true }
        return false
    }

    public var isUnknownBlocked: Bool {
        if case .unknown(let info) = self {
            return !info.canRetryAfterConfirm
        }
        return false
    }

    public var canSubmit: Bool {
        !isSubmitting && !isUnknownBlocked
    }
}

/// In-memory session-scoped tracker so closing and reopening a sheet after an unknown write
/// still warns the user and blocks accidental duplicate submission until verified.
public final class PendingUnknownWriteTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var unknownRenewals: [String: (stamp: SessionStamp, baselineExpiry: String, baselinePaymentIDs: Set<String>, info: UnknownWriteInfo)] = [:]

    public init() {}

    private func key(stamp: SessionStamp, subscriptionID: String) -> String {
        "\(stamp.serverID)#\(stamp.epoch)#\(subscriptionID)"
    }

    public func recordUnknownRenew(
        stamp: SessionStamp,
        subscriptionID: String,
        baselineExpiry: String,
        baselinePaymentIDs: Set<String>,
        info: UnknownWriteInfo
    ) {
        lock.lock()
        unknownRenewals[key(stamp: stamp, subscriptionID: subscriptionID)] = (stamp, baselineExpiry, baselinePaymentIDs, info)
        lock.unlock()
    }

    public func pendingRenew(stamp: SessionStamp, subscriptionID: String) -> (baselineExpiry: String, baselinePaymentIDs: Set<String>, info: UnknownWriteInfo)? {
        lock.lock()
        defer { lock.unlock() }
        guard let item = unknownRenewals[key(stamp: stamp, subscriptionID: subscriptionID)], item.stamp == stamp else {
            return nil
        }
        return (item.baselineExpiry, item.baselinePaymentIDs, item.info)
    }

    public func clearRenew(stamp: SessionStamp, subscriptionID: String) {
        lock.lock()
        unknownRenewals.removeValue(forKey: key(stamp: stamp, subscriptionID: subscriptionID))
        lock.unlock()
    }

    public func clearAll() {
        lock.lock()
        unknownRenewals.removeAll()
        lock.unlock()
    }
}

/// Guards non-idempotent renewal POSTs against double taps, unknown network outcomes,
/// and sheet close/reopen before read-back verification.
public final class RenewSubmissionGuard: @unchecked Sendable {
    public let subscriptionID: String
    public private(set) var baselineExpiry: String
    public private(set) var baselinePaymentIDs: Set<String>
    public private(set) var state: WriteOutcomeState

    private let tracker: PendingUnknownWriteTracker?

    public init(
        subscription: Subscription,
        stamp: SessionStamp? = nil,
        tracker: PendingUnknownWriteTracker? = nil
    ) {
        self.subscriptionID = subscription.id
        self.tracker = tracker
        if let stamp, let pending = tracker?.pendingRenew(stamp: stamp, subscriptionID: subscription.id) {
            self.baselineExpiry = pending.baselineExpiry
            self.baselinePaymentIDs = pending.baselinePaymentIDs
            self.state = .unknown(pending.info)
        } else {
            self.baselineExpiry = subscription.expiryDate
            self.baselinePaymentIDs = Set(subscription.paymentHistory.map(\.id))
            self.state = .idle
        }
    }

    public var canSubmit: Bool { state.canSubmit }

    @discardableResult
    public func submit(
        stamp: SessionStamp?,
        coordinator: SessionCoordinator,
        paymentDate: String?,
        amount: Double?,
        periodMultiplier: Int,
        note: String?
    ) async -> WriteOutcomeState {
        guard canSubmit else { return state }
        state = .submitting

        guard let stamp,
              await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            state = .failed("当前会话已失效，请重新登录")
            return state
        }

        do {
            let updated = try await SubscriptionRepository(client: client).renew(
                id: subscriptionID,
                paymentDate: paymentDate,
                amount: amount,
                periodMultiplier: periodMultiplier,
                note: note
            )
            guard await coordinator.isCurrent(stamp: stamp) else {
                state = .failed("会话已切换，已忽略旧结果")
                return state
            }
            tracker?.clearRenew(stamp: stamp, subscriptionID: subscriptionID)
            state = .committed(updated)
            return state
        } catch let apiError as APIError {
            guard await coordinator.isCurrent(stamp: stamp) else {
                state = .failed("会话已切换，已忽略旧结果")
                return state
            }
            if apiError.isNetworkError {
                let info = UnknownWriteInfo(
                    message: "网络中断，无法确认续订是否已写入服务端。已锁定再次提交，请先点击「刷新核对」。"
                )
                tracker?.recordUnknownRenew(
                    stamp: stamp,
                    subscriptionID: subscriptionID,
                    baselineExpiry: baselineExpiry,
                    baselinePaymentIDs: baselinePaymentIDs,
                    info: info
                )
                state = .unknown(info)
            } else {
                state = .failed(apiError.localizedDescription)
            }
            return state
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else {
                state = .failed("会话已切换，已忽略旧结果")
                return state
            }
            state = .failed(error.localizedDescription)
            return state
        }
    }

    @discardableResult
    public func verifyByReadBack(
        stamp: SessionStamp?,
        coordinator: SessionCoordinator
    ) async -> WriteOutcomeState {
        guard case .unknown(var info) = state else { return state }
        info.isVerifying = true
        info.verificationMessage = "正在从服务端核对续订与付款记录…"
        state = .unknown(info)

        guard let stamp,
              await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            info.isVerifying = false
            info.verificationMessage = "会话已切换，核对已取消。"
            state = .unknown(info)
            return state
        }

        do {
            let fetched = try await SubscriptionRepository(client: client).getByID(subscriptionID)
            guard await coordinator.isCurrent(stamp: stamp) else {
                info.isVerifying = false
                info.verificationMessage = "会话已切换，核对结果已忽略。"
                state = .unknown(info)
                return state
            }
            let currentIDs = Set(fetched.paymentHistory.map(\.id))
            let newPayments = currentIDs.subtracting(baselinePaymentIDs)
            if !newPayments.isEmpty || fetched.expiryDate != baselineExpiry {
                tracker?.clearRenew(stamp: stamp, subscriptionID: subscriptionID)
                state = .committed(fetched)
                return state
            }
            info.isVerifying = false
            info.verificationMessage = "服务端暂未出现新的付款记录或到期日变更，您可安全重试。"
            info.canRetryAfterConfirm = true
            info.requiresManualOverride = false
            tracker?.recordUnknownRenew(
                stamp: stamp,
                subscriptionID: subscriptionID,
                baselineExpiry: baselineExpiry,
                baselinePaymentIDs: baselinePaymentIDs,
                info: info
            )
            state = .unknown(info)
            return state
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else { return state }
            info.isVerifying = false
            info.verificationMessage = "核对失败：\(error.localizedDescription)。仍无法确认结果，请确认后再决定是否解锁重试。"
            info.canRetryAfterConfirm = false
            info.requiresManualOverride = true
            state = .unknown(info)
            return state
        }
    }

    public func unlockRetryAfterManualConfirmation(stamp: SessionStamp?) {
        guard case .unknown(var info) = state else { return }
        info.canRetryAfterConfirm = true
        info.requiresManualOverride = false
        info.verificationMessage = "已手动解锁重试，请确认服务端确实未重复扣费。"
        state = .unknown(info)
        if let stamp {
            tracker?.recordUnknownRenew(
                stamp: stamp,
                subscriptionID: subscriptionID,
                baselineExpiry: baselineExpiry,
                baselinePaymentIDs: baselinePaymentIDs,
                info: info
            )
        }
    }
}

/// Guards create, clone, and edit submissions against duplicate POSTs on unknown network outcomes.
/// Create/clone read-back compares ONLY newly added IDs and exact field matches (never guesses by name alone).
public final class SubscriptionSaveGuard: @unchecked Sendable {
    public let mode: SubscriptionFormMode
    public let editingID: String?
    public private(set) var baselineIDs: Set<String>
    public private(set) var lastSubmittedPayload: SubscriptionWritePayload?
    public private(set) var remoteDeleted = false
    public private(set) var state: WriteOutcomeState = .idle

    public init(
        mode: SubscriptionFormMode,
        editingID: String?,
        existingSubscriptionIDs: Set<String> = []
    ) {
        self.mode = mode
        self.editingID = editingID
        self.baselineIDs = existingSubscriptionIDs
    }

    public var canSubmit: Bool {
        !remoteDeleted && state.canSubmit
    }

    @discardableResult
    public func submit(
        payload: SubscriptionWritePayload,
        stamp: SessionStamp?,
        coordinator: SessionCoordinator
    ) async -> WriteOutcomeState {
        guard canSubmit else { return state }
        lastSubmittedPayload = payload
        state = .submitting

        guard let stamp,
              await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            state = .failed("当前会话已失效，请重新登录")
            return state
        }

        let repo = SubscriptionRepository(client: client)
        do {
            let saved: Subscription
            if mode == .edit, let editingID {
                saved = try await repo.update(id: editingID, payload: payload)
            } else {
                saved = try await repo.create(payload)
            }
            guard await coordinator.isCurrent(stamp: stamp) else {
                state = .failed("会话已切换，已忽略旧结果")
                return state
            }
            state = .committed(saved)
            return state
        } catch let apiError as APIError {
            guard await coordinator.isCurrent(stamp: stamp) else {
                state = .failed("会话已切换，已忽略旧结果")
                return state
            }
            if mode == .edit && apiError.statusCode == 404 {
                remoteDeleted = true
                state = .failed("订阅已在服务端被删除，未自动新建。")
            } else if apiError.isNetworkError {
                state = .unknown(
                    UnknownWriteInfo(
                        message: "网络中断，无法确认服务端是否已保存。为避免重复创建，已锁定再次提交，请先「刷新核对」。"
                    )
                )
            } else {
                state = .failed(apiError.localizedDescription)
            }
            return state
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else {
                state = .failed("会话已切换，已忽略旧结果")
                return state
            }
            state = .failed(error.localizedDescription)
            return state
        }
    }

    @discardableResult
    public func verifyByReadBack(
        stamp: SessionStamp?,
        coordinator: SessionCoordinator
    ) async -> WriteOutcomeState {
        guard case .unknown(var info) = state else { return state }
        info.isVerifying = true
        info.verificationMessage = "正在从服务端核对保存结果…"
        state = .unknown(info)

        guard let stamp,
              await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            info.isVerifying = false
            info.verificationMessage = "会话已切换，核对已取消。"
            state = .unknown(info)
            return state
        }

        let repo = SubscriptionRepository(client: client)
        do {
            if mode == .edit, let editingID {
                let fetched = try await repo.getByID(editingID)
                guard await coordinator.isCurrent(stamp: stamp) else { return state }
                if let submitted = lastSubmittedPayload, matchesPayload(fetched, submitted) {
                    state = .committed(fetched)
                } else {
                    info.isVerifying = false
                    info.verificationMessage = "服务端当前内容与本次修改不一致，您可安全重试保存。"
                    info.canRetryAfterConfirm = true
                    info.requiresManualOverride = false
                    state = .unknown(info)
                }
                return state
            }

            let all = try await repo.list()
            guard await coordinator.isCurrent(stamp: stamp) else { return state }
            let newItems = all.filter { !baselineIDs.contains($0.id) }

            if newItems.isEmpty {
                info.isVerifying = false
                info.verificationMessage = "未发现新增订阅记录，可安全重试保存。"
                info.canRetryAfterConfirm = true
                info.requiresManualOverride = false
                state = .unknown(info)
                return state
            }

            if let submitted = lastSubmittedPayload {
                let exactMatches = newItems.filter { matchesPayload($0, submitted) }
                if exactMatches.count == 1 {
                    state = .committed(exactMatches[0])
                    return state
                }
            }

            // Ambiguous new items: NEVER guess by name alone; keep blocked until user explicitly confirms.
            info.isVerifying = false
            info.verificationMessage = "检测到 \(newItems.count) 条新增记录但无法唯一匹配本次提交，已继续阻止重复创建；请先在列表中确认。"
            info.canRetryAfterConfirm = false
            info.requiresManualOverride = true
            state = .unknown(info)
            return state
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else { return state }
            info.isVerifying = false
            info.verificationMessage = "核对失败：\(error.localizedDescription)。请确认网络后重试核对，或明确确认解锁。"
            info.canRetryAfterConfirm = false
            info.requiresManualOverride = true
            state = .unknown(info)
            return state
        }
    }

    public func unlockRetryAfterManualConfirmation() {
        guard case .unknown(var info) = state else { return }
        info.canRetryAfterConfirm = true
        info.requiresManualOverride = false
        info.verificationMessage = "已手动解锁重试，请确认服务端无重复订阅。"
        state = .unknown(info)
    }

    private func matchesPayload(_ sub: Subscription, _ payload: SubscriptionWritePayload) -> Bool {
        guard sub.name == payload.name else { return false }
        guard sub.category == payload.category else { return false }
        guard sub.currency == payload.currency else { return false }
        guard sub.periodValue == payload.periodValue && sub.periodUnit == payload.periodUnit else { return false }
        let expMatch = sub.expiryDate.prefix(10) == payload.expiryDate.prefix(10)
        guard expMatch else { return false }
        switch (sub.amount, payload.amount) {
        case (nil, nil): return true
        case (let a?, let b?): return abs(a - b) < 0.005
        default: return false
        }
    }
}
