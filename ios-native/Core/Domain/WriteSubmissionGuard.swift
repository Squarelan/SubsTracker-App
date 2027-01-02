import Foundation

public enum UnknownVerificationStatus: Equatable, Sendable {
    case unverified
    case notObservedYet
    case ambiguousExternalChange
    case verificationFailed
    case manuallyUnlocked
}

public struct UnknownWriteInfo: Equatable, Sendable {
    public let message: String
    public var status: UnknownVerificationStatus
    public var isVerifying: Bool
    public var verificationMessage: String?
    public var canRetryAfterConfirm: Bool
    public var requiresManualOverride: Bool

    public init(
        message: String,
        status: UnknownVerificationStatus = .unverified,
        isVerifying: Bool = false,
        verificationMessage: String? = nil,
        canRetryAfterConfirm: Bool = false,
        requiresManualOverride: Bool = true
    ) {
        self.message = message
        self.status = status
        self.isVerifying = isVerifying
        self.verificationMessage = verificationMessage
        self.canRetryAfterConfirm = status == .manuallyUnlocked ? canRetryAfterConfirm : false
        self.requiresManualOverride = status == .manuallyUnlocked ? requiresManualOverride : true
    }
}

public struct SubmittedRenewIntent: Equatable, Sendable {
    public let paymentDate: String?
    public let amount: Double?
    public let periodMultiplier: Int
    public let note: String?

    public init(paymentDate: String?, amount: Double?, periodMultiplier: Int, note: String?) {
        self.paymentDate = paymentDate
        self.amount = amount
        self.periodMultiplier = periodMultiplier
        self.note = note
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

public struct PendingRenewEntry: Equatable, Sendable {
    public let stamp: SessionStamp
    public let baselineExpiry: String
    public let baselineAmount: Double?
    public let baselinePaymentIDs: Set<String>
    public let submittedIntent: SubmittedRenewIntent?
    public let info: UnknownWriteInfo
}

public struct PendingSaveEntry: Equatable, Sendable {
    public let stamp: SessionStamp
    public let mode: SubscriptionFormMode
    public let editingID: String?
    public let cloneSourceID: String?
    public let payloadSignature: String
    public let baselineIDs: Set<String>
    public let baselineSubscription: Subscription?
    public let submittedPayload: SubscriptionWritePayload
    public let info: UnknownWriteInfo
}

/// In-memory session-scoped tracker so closing and reopening a sheet after an unknown write
/// still warns the user and blocks accidental duplicate submission until verified or explicitly unlocked.
public final class PendingUnknownWriteTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var unknownRenewals: [String: PendingRenewEntry] = [:]
    private var unknownSaves: [String: PendingSaveEntry] = [:]
    private var inFlightRenewKeys: Set<String> = []
    private var inFlightSaveKeys: Set<String> = []

    public init() {}

    private func renewKey(stamp: SessionStamp, subscriptionID: String) -> String {
        "\(stamp.serverID)#\(stamp.epoch)#renew#\(subscriptionID)"
    }

    private func saveKey(
        stamp: SessionStamp,
        mode: SubscriptionFormMode,
        editingID: String?,
        cloneSourceID: String?,
        payloadSignature: String
    ) -> String {
        switch mode {
        case .edit:
            return "\(stamp.serverID)#\(stamp.epoch)#edit#\(editingID ?? payloadSignature)"
        case .clone:
            return "\(stamp.serverID)#\(stamp.epoch)#clone#\(cloneSourceID ?? payloadSignature)"
        case .create:
            return "\(stamp.serverID)#\(stamp.epoch)#create#\(payloadSignature)"
        }
    }

    public static func normalizedRulesSignature(_ rules: [ReminderRule]) -> [String] {
        rules.map { r in
            [
                r.type,
                "\(r.value)",
                r.unit,
                r.matchMode ?? "",
                r.repeatInWindow ?? "",
                "\(r.repeatInterval ?? 0)",
                r.repeatUntil,
                "\(r.isEnabled)"
            ].joined(separator: ":")
        }.sorted()
    }

    public static func payloadSignature(_ payload: SubscriptionWritePayload) -> String {
        let amtStr = payload.amount.map { String(format: "%.4f", $0) } ?? "<nil>"
        let startStr = payload.startDate?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(10).description ?? "<nil>"
        let expStr = payload.expiryDate?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(10).description ?? "<nil>"
        let effEndOfMonth = payload.useLunar ? false : payload.endOfMonth
        let rulesSig = normalizedRulesSignature(payload.reminderRules).joined(separator: ";")
        return [
            payload.name.trimmingCharacters(in: .whitespacesAndNewlines),
            payload.subscriptionMode,
            payload.expiryAction ?? "<nil>",
            payload.customType.trimmingCharacters(in: .whitespacesAndNewlines),
            payload.category.trimmingCharacters(in: .whitespacesAndNewlines),
            startStr,
            expStr,
            payload.periodValue.map(String.init) ?? "<nil>",
            payload.periodUnit ?? "<nil>",
            "\(effEndOfMonth)",
            payload.notes.trimmingCharacters(in: .whitespacesAndNewlines),
            amtStr,
            payload.currency.uppercased(),
            "\(payload.isActive)",
            "\(payload.autoRenew)",
            "\(payload.useLunar)",
            rulesSig
        ].joined(separator: "|")
    }

    // MARK: Renew tracking

    public func recordUnknownRenew(
        stamp: SessionStamp,
        subscriptionID: String,
        baselineExpiry: String,
        baselineAmount: Double? = nil,
        baselinePaymentIDs: Set<String>,
        submittedIntent: SubmittedRenewIntent? = nil,
        info: UnknownWriteInfo
    ) {
        lock.lock()
        unknownRenewals[renewKey(stamp: stamp, subscriptionID: subscriptionID)] = PendingRenewEntry(
            stamp: stamp,
            baselineExpiry: baselineExpiry,
            baselineAmount: baselineAmount,
            baselinePaymentIDs: baselinePaymentIDs,
            submittedIntent: submittedIntent,
            info: info
        )
        lock.unlock()
    }

    public func pendingRenew(stamp: SessionStamp, subscriptionID: String) -> PendingRenewEntry? {
        lock.lock()
        defer { lock.unlock() }
        guard let item = unknownRenewals[renewKey(stamp: stamp, subscriptionID: subscriptionID)],
              item.stamp == stamp else {
            return nil
        }
        return item
    }

    public func clearRenew(stamp: SessionStamp, subscriptionID: String) {
        lock.lock()
        unknownRenewals.removeValue(forKey: renewKey(stamp: stamp, subscriptionID: subscriptionID))
        lock.unlock()
    }

    // MARK: Create / Clone / Edit tracking

    public func recordUnknownSave(
        stamp: SessionStamp,
        mode: SubscriptionFormMode,
        editingID: String?,
        cloneSourceID: String?,
        baselineIDs: Set<String>,
        baselineSubscription: Subscription?,
        submittedPayload: SubscriptionWritePayload,
        info: UnknownWriteInfo
    ) {
        let sig = Self.payloadSignature(submittedPayload)
        let key = saveKey(stamp: stamp, mode: mode, editingID: editingID, cloneSourceID: cloneSourceID, payloadSignature: sig)
        lock.lock()
        unknownSaves[key] = PendingSaveEntry(
            stamp: stamp,
            mode: mode,
            editingID: editingID,
            cloneSourceID: cloneSourceID,
            payloadSignature: sig,
            baselineIDs: baselineIDs,
            baselineSubscription: baselineSubscription,
            submittedPayload: submittedPayload,
            info: info
        )
        lock.unlock()
    }

    public func pendingSave(
        stamp: SessionStamp,
        mode: SubscriptionFormMode,
        editingID: String?,
        cloneSourceID: String?,
        payloadSignature: String? = nil
    ) -> PendingSaveEntry? {
        if mode == .create, payloadSignature == nil {
            return nil
        }
        let key = saveKey(
            stamp: stamp,
            mode: mode,
            editingID: editingID,
            cloneSourceID: cloneSourceID,
            payloadSignature: payloadSignature ?? ""
        )
        lock.lock()
        defer { lock.unlock() }
        guard let item = unknownSaves[key], item.stamp == stamp else {
            return nil
        }
        return item
    }

    public func clearSave(
        stamp: SessionStamp,
        mode: SubscriptionFormMode,
        editingID: String?,
        cloneSourceID: String?,
        payloadSignature: String?
    ) {
        if mode == .create, payloadSignature == nil {
            return
        }
        let key = saveKey(
            stamp: stamp,
            mode: mode,
            editingID: editingID,
            cloneSourceID: cloneSourceID,
            payloadSignature: payloadSignature ?? ""
        )
        lock.lock()
        unknownSaves.removeValue(forKey: key)
        lock.unlock()
    }

    public func beginInFlightRenew(stamp: SessionStamp, subscriptionID: String) -> Bool {
        let key = renewKey(stamp: stamp, subscriptionID: subscriptionID)
        lock.lock()
        defer { lock.unlock() }
        return inFlightRenewKeys.insert(key).inserted
    }

    public func endInFlightRenew(stamp: SessionStamp, subscriptionID: String) {
        let key = renewKey(stamp: stamp, subscriptionID: subscriptionID)
        lock.lock()
        inFlightRenewKeys.remove(key)
        lock.unlock()
    }

    public func beginInFlightSave(
        stamp: SessionStamp,
        mode: SubscriptionFormMode,
        editingID: String?,
        cloneSourceID: String?,
        payloadSignature: String
    ) -> Bool {
        let key = saveKey(stamp: stamp, mode: mode, editingID: editingID, cloneSourceID: cloneSourceID, payloadSignature: payloadSignature)
        lock.lock()
        defer { lock.unlock() }
        return inFlightSaveKeys.insert(key).inserted
    }

    public func endInFlightSave(
        stamp: SessionStamp,
        mode: SubscriptionFormMode,
        editingID: String?,
        cloneSourceID: String?,
        payloadSignature: String
    ) {
        let key = saveKey(stamp: stamp, mode: mode, editingID: editingID, cloneSourceID: cloneSourceID, payloadSignature: payloadSignature)
        lock.lock()
        inFlightSaveKeys.remove(key)
        lock.unlock()
    }

    public func clearAll() {
        lock.lock()
        unknownRenewals.removeAll()
        unknownSaves.removeAll()
        inFlightRenewKeys.removeAll()
        inFlightSaveKeys.removeAll()
        lock.unlock()
    }
}

/// Guards non-idempotent renewal POSTs against double taps, unknown network outcomes,
/// false-commit on external client mutations, and sheet close/reopen before read-back verification.
public final class RenewSubmissionGuard: @unchecked Sendable {
    public let subscriptionID: String
    public private(set) var baselineExpiry: String
    public private(set) var baselineAmount: Double?
    public private(set) var baselinePaymentIDs: Set<String>
    public private(set) var submittedIntent: SubmittedRenewIntent?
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
            self.baselineAmount = pending.baselineAmount ?? subscription.amount
            self.baselinePaymentIDs = pending.baselinePaymentIDs
            self.submittedIntent = pending.submittedIntent
            self.state = .unknown(pending.info)
        } else {
            self.baselineExpiry = subscription.expiryDate
            self.baselineAmount = subscription.amount
            self.baselinePaymentIDs = Set(subscription.paymentHistory.map(\.id))
            self.submittedIntent = nil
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
        let intent = SubmittedRenewIntent(
            paymentDate: paymentDate,
            amount: amount,
            periodMultiplier: periodMultiplier,
            note: note
        )
        submittedIntent = intent
        state = .submitting

        guard let stamp,
              await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            state = .failed("当前会话已失效，请重新登录")
            return state
        }

        if let tracker {
            guard tracker.beginInFlightRenew(stamp: stamp, subscriptionID: subscriptionID) else {
                state = .failed("该订阅正在另一窗口中提交续订，请勿重复操作")
                return state
            }
        }
        defer {
            tracker?.endInFlightRenew(stamp: stamp, subscriptionID: subscriptionID)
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
                    message: "网络中断，无法确认续订是否已写入服务端。已锁定再次提交，请先点击「刷新核对」。",
                    status: .unverified
                )
                tracker?.recordUnknownRenew(
                    stamp: stamp,
                    subscriptionID: subscriptionID,
                    baselineExpiry: baselineExpiry,
                    baselineAmount: baselineAmount,
                    baselinePaymentIDs: baselinePaymentIDs,
                    submittedIntent: intent,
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
            info.status = .verificationFailed
            info.verificationMessage = "会话已切换，核对已取消。"
            info.canRetryAfterConfirm = false
            info.requiresManualOverride = true
            state = .unknown(info)
            return state
        }

        do {
            let fetched = try await SubscriptionRepository(client: client).getByID(subscriptionID)
            guard await coordinator.isCurrent(stamp: stamp) else {
                info.isVerifying = false
                info.status = .verificationFailed
                info.verificationMessage = "会话已切换，核对结果已忽略。"
                info.canRetryAfterConfirm = false
                info.requiresManualOverride = true
                state = .unknown(info)
                return state
            }

            let newPayments = fetched.paymentHistory.filter { !baselinePaymentIDs.contains($0.id) }
            let expiryChanged = fetched.expiryDate != baselineExpiry

            if let intent = submittedIntent,
               newPayments.count == 1,
               expiryChanged,
               matchesRenewIntent(newPayments[0], intent: intent, baselineAmount: baselineAmount) {
                tracker?.clearRenew(stamp: stamp, subscriptionID: subscriptionID)
                state = .committed(fetched)
                return state
            }

            info.isVerifying = false
            info.canRetryAfterConfirm = false
            info.requiresManualOverride = true

            if newPayments.isEmpty && !expiryChanged {
                info.status = .notObservedYet
                info.verificationMessage = "服务端暂未观测到本次续订写入。若网络存在延迟，服务端仍可能稍后落库；建议稍后再次「刷新核对」，或在确认无重复扣费风险后点击「解锁重试」。"
            } else {
                info.status = .ambiguousExternalChange
                info.verificationMessage = "服务端数据已发生变化，但与本次续订参数不完全匹配（可能来自其他客户端修改或存在多笔新增付款）。已阻止自动确认与重复提交，请核实后决定。"
            }

            tracker?.recordUnknownRenew(
                stamp: stamp,
                subscriptionID: subscriptionID,
                baselineExpiry: baselineExpiry,
                baselineAmount: baselineAmount,
                baselinePaymentIDs: baselinePaymentIDs,
                submittedIntent: submittedIntent,
                info: info
            )
            state = .unknown(info)
            return state
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else { return state }
            info.isVerifying = false
            info.status = .verificationFailed
            info.verificationMessage = "核对失败：\(error.localizedDescription)。仍无法确认结果，请确认后再决定是否解锁重试。"
            info.canRetryAfterConfirm = false
            info.requiresManualOverride = true
            state = .unknown(info)
            return state
        }
    }

    public func unlockRetryAfterManualConfirmation(stamp: SessionStamp?) {
        guard case .unknown(var info) = state else { return }
        info.status = .manuallyUnlocked
        info.canRetryAfterConfirm = true
        info.requiresManualOverride = false
        info.verificationMessage = "已手动确认重复扣费风险并解锁重试，请确保服务端确实未入账。"
        state = .unknown(info)
        if let stamp {
            tracker?.recordUnknownRenew(
                stamp: stamp,
                subscriptionID: subscriptionID,
                baselineExpiry: baselineExpiry,
                baselineAmount: baselineAmount,
                baselinePaymentIDs: baselinePaymentIDs,
                submittedIntent: submittedIntent,
                info: info
            )
        }
    }

    private func matchesRenewIntent(
        _ payment: PaymentRecord,
        intent: SubmittedRenewIntent,
        baselineAmount: Double?
    ) -> Bool {
        if let d = intent.paymentDate?.trimmingCharacters(in: .whitespacesAndNewlines), !d.isEmpty {
            guard payment.date.prefix(10) == d.prefix(10) else { return false }
        }
        if let expectedAmt = intent.amount ?? baselineAmount {
            guard abs(payment.amount - expectedAmt) < 0.005 else { return false }
        }
        if let expectedNote = intent.note?.trimmingCharacters(in: .whitespacesAndNewlines), !expectedNote.isEmpty {
            guard payment.note.trimmingCharacters(in: .whitespacesAndNewlines) == expectedNote else { return false }
        }
        return true
    }
}

/// Guards create, clone, and edit submissions against duplicate POSTs/PUTs on unknown network outcomes.
/// Verifies all 16 payload fields on read-back and persists unknown state across close/reopen via PendingUnknownWriteTracker.
public final class SubscriptionSaveGuard: @unchecked Sendable {
    public let mode: SubscriptionFormMode
    public let editingID: String?
    public let cloneSourceID: String?
    public private(set) var baselineIDs: Set<String>
    public private(set) var baselineSubscription: Subscription?
    public private(set) var lastSubmittedPayload: SubscriptionWritePayload?
    public private(set) var remoteDeleted = false
    public private(set) var state: WriteOutcomeState

    private let tracker: PendingUnknownWriteTracker?

    public init(
        mode: SubscriptionFormMode,
        editingID: String?,
        existingSubscriptionIDs: Set<String> = [],
        baselineSubscription: Subscription? = nil,
        cloneSourceID: String? = nil,
        stamp: SessionStamp? = nil,
        tracker: PendingUnknownWriteTracker? = nil
    ) {
        self.mode = mode
        self.editingID = editingID
        self.cloneSourceID = cloneSourceID
        self.tracker = tracker

        if let stamp,
           (mode == .edit || mode == .clone),
           let pending = tracker?.pendingSave(
               stamp: stamp,
               mode: mode,
               editingID: editingID,
               cloneSourceID: cloneSourceID
           ) {
            self.baselineIDs = pending.baselineIDs
            self.baselineSubscription = pending.baselineSubscription ?? baselineSubscription
            self.lastSubmittedPayload = pending.submittedPayload
            self.state = .unknown(pending.info)
        } else {
            self.baselineIDs = existingSubscriptionIDs
            self.baselineSubscription = baselineSubscription
            self.lastSubmittedPayload = nil
            self.state = .idle
        }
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

        // For create/clone, consult tracker using normalized payload signature so closing & reopening
        // with the same draft stays blocked without blocking unrelated new subscriptions.
        let sig = PendingUnknownWriteTracker.payloadSignature(payload)
        if let stamp,
           (mode == .create || mode == .clone),
           let pending = tracker?.pendingSave(
               stamp: stamp,
               mode: mode,
               editingID: editingID,
               cloneSourceID: cloneSourceID,
               payloadSignature: sig
           ),
           !pending.info.canRetryAfterConfirm {
            baselineIDs = pending.baselineIDs
            baselineSubscription = pending.baselineSubscription ?? baselineSubscription
            lastSubmittedPayload = pending.submittedPayload
            state = .unknown(pending.info)
            return state
        }

        lastSubmittedPayload = payload
        state = .submitting

        guard let stamp,
              await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            state = .failed("当前会话已失效，请重新登录")
            return state
        }

        if let tracker {
            guard tracker.beginInFlightSave(
                stamp: stamp,
                mode: mode,
                editingID: editingID,
                cloneSourceID: cloneSourceID,
                payloadSignature: sig
            ) else {
                state = .failed("该订阅正在另一窗口中提交保存，请勿重复操作")
                return state
            }
        }
        defer {
            tracker?.endInFlightSave(
                stamp: stamp,
                mode: mode,
                editingID: editingID,
                cloneSourceID: cloneSourceID,
                payloadSignature: sig
            )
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
            tracker?.clearSave(
                stamp: stamp,
                mode: mode,
                editingID: editingID,
                cloneSourceID: cloneSourceID,
                payloadSignature: sig
            )
            state = .committed(saved)
            return state
        } catch let apiError as APIError {
            guard await coordinator.isCurrent(stamp: stamp) else {
                state = .failed("会话已切换，已忽略旧结果")
                return state
            }
            if mode == .edit && apiError.statusCode == 404 {
                remoteDeleted = true
                tracker?.clearSave(
                    stamp: stamp,
                    mode: mode,
                    editingID: editingID,
                    cloneSourceID: cloneSourceID,
                    payloadSignature: sig
                )
                state = .failed("订阅已在服务端被删除，未自动新建。")
            } else if apiError.isNetworkError {
                let info = UnknownWriteInfo(
                    message: "网络中断，无法确认服务端是否已保存。为避免重复创建，已锁定再次提交，请先「刷新核对」。",
                    status: .unverified
                )
                tracker?.recordUnknownSave(
                    stamp: stamp,
                    mode: mode,
                    editingID: editingID,
                    cloneSourceID: cloneSourceID,
                    baselineIDs: baselineIDs,
                    baselineSubscription: baselineSubscription,
                    submittedPayload: payload,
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
        info.verificationMessage = "正在从服务端核对保存结果…"
        state = .unknown(info)

        guard let stamp,
              await coordinator.isCurrent(stamp: stamp),
              let client = await coordinator.currentClient() else {
            info.isVerifying = false
            info.status = .verificationFailed
            info.verificationMessage = "会话已切换，核对已取消。"
            info.canRetryAfterConfirm = false
            info.requiresManualOverride = true
            state = .unknown(info)
            return state
        }

        let repo = SubscriptionRepository(client: client)
        let sig = lastSubmittedPayload.map { PendingUnknownWriteTracker.payloadSignature($0) }

        do {
            if mode == .edit, let editingID {
                let fetched = try await repo.getForEditing(editingID)
                guard await coordinator.isCurrent(stamp: stamp) else { return state }
                guard let submitted = lastSubmittedPayload else {
                    info.isVerifying = false
                    info.status = .ambiguousExternalChange
                    info.verificationMessage = "缺少原始提交参数，无法自动核对；请人工确认后决定。"
                    info.canRetryAfterConfirm = false
                    info.requiresManualOverride = true
                    state = .unknown(info)
                    return state
                }

                if let baseline = baselineSubscription {
                    if matchesAllPayloadFields(baseline, submitted) {
                        info.isVerifying = false
                        info.status = .ambiguousExternalChange
                        info.verificationMessage = "本次提交与编辑前记录无可见字段差异，无法通过回读自动确认结果。"
                        info.canRetryAfterConfirm = false
                        info.requiresManualOverride = true
                    } else if matchesAllPayloadFields(fetched, submitted) {
                        tracker?.clearSave(stamp: stamp, mode: mode, editingID: editingID, cloneSourceID: cloneSourceID, payloadSignature: sig)
                        state = .committed(fetched)
                        return state
                    } else if matchesBaseline(fetched, baseline) {
                        info.isVerifying = false
                        info.status = .notObservedYet
                        info.verificationMessage = "服务端暂未观测到本次修改。若网络存在延迟，服务端仍可能稍后落库；建议稍后再次「刷新核对」，或在确认无重复覆盖风险后点击「解锁重试」。"
                        info.canRetryAfterConfirm = false
                        info.requiresManualOverride = true
                    } else {
                        info.isVerifying = false
                        info.status = .ambiguousExternalChange
                        info.verificationMessage = "服务端记录已发生变化，但与本次提交的所有字段不完全一致（可能来自其他客户端修改或返回字段不完整）。已阻止自动确认。"
                        info.canRetryAfterConfirm = false
                        info.requiresManualOverride = true
                    }
                } else if matchesAllPayloadFields(fetched, submitted) {
                    tracker?.clearSave(stamp: stamp, mode: mode, editingID: editingID, cloneSourceID: cloneSourceID, payloadSignature: sig)
                    state = .committed(fetched)
                    return state
                } else {
                    info.isVerifying = false
                    info.status = .notObservedYet
                    info.verificationMessage = "服务端暂未观测到本次修改。若网络存在延迟，建议稍后再次「刷新核对」，或在确认无风险后点击「解锁重试」。"
                    info.canRetryAfterConfirm = false
                    info.requiresManualOverride = true
                }

                if let submittedPayload = lastSubmittedPayload {
                    tracker?.recordUnknownSave(
                        stamp: stamp,
                        mode: mode,
                        editingID: editingID,
                        cloneSourceID: cloneSourceID,
                        baselineIDs: baselineIDs,
                        baselineSubscription: baselineSubscription,
                        submittedPayload: submittedPayload,
                        info: info
                    )
                }
                state = .unknown(info)
                return state
            }

            let all = try await repo.list()
            guard await coordinator.isCurrent(stamp: stamp) else { return state }
            let newItems = all.filter { !baselineIDs.contains($0.id) }

            if newItems.isEmpty {
                info.isVerifying = false
                info.status = .notObservedYet
                info.verificationMessage = "服务端暂未观测到新增订阅。若网络存在延迟，服务端仍可能稍后落库；建议稍后再次「刷新核对」，或在确认无重复创建风险后点击「解锁重试」。"
                info.canRetryAfterConfirm = false
                info.requiresManualOverride = true
            } else if let submitted = lastSubmittedPayload {
                let exactMatches = newItems.filter { matchesAllPayloadFields($0, submitted) }
                if newItems.count == 1 && exactMatches.count == 1 {
                    tracker?.clearSave(stamp: stamp, mode: mode, editingID: editingID, cloneSourceID: cloneSourceID, payloadSignature: sig)
                    state = .committed(exactMatches[0])
                    return state
                }
                info.isVerifying = false
                info.status = .ambiguousExternalChange
                info.verificationMessage = "检测到 \(newItems.count) 条新增记录但无法唯一匹配本次提交的全部字段（可能来自其他客户端创建）。已继续阻止重复创建；请先在列表中确认。"
                info.canRetryAfterConfirm = false
                info.requiresManualOverride = true
            } else {
                info.isVerifying = false
                info.status = .ambiguousExternalChange
                info.verificationMessage = "检测到 \(newItems.count) 条新增记录但缺少原始提交参数，已阻止自动确认。"
                info.canRetryAfterConfirm = false
                info.requiresManualOverride = true
            }

            if let submittedPayload = lastSubmittedPayload {
                tracker?.recordUnknownSave(
                    stamp: stamp,
                    mode: mode,
                    editingID: editingID,
                    cloneSourceID: cloneSourceID,
                    baselineIDs: baselineIDs,
                    baselineSubscription: baselineSubscription,
                    submittedPayload: submittedPayload,
                    info: info
                )
            }
            state = .unknown(info)
            return state
        } catch {
            guard await coordinator.isCurrent(stamp: stamp) else { return state }
            info.isVerifying = false
            info.status = .verificationFailed
            info.verificationMessage = "核对失败：\(error.localizedDescription)。请确认网络后重试核对，或明确确认解锁。"
            info.canRetryAfterConfirm = false
            info.requiresManualOverride = true
            state = .unknown(info)
            return state
        }
    }

    public func unlockRetryAfterManualConfirmation(stamp: SessionStamp? = nil) {
        guard case .unknown(var info) = state else { return }
        info.status = .manuallyUnlocked
        info.canRetryAfterConfirm = true
        info.requiresManualOverride = false
        info.verificationMessage = "已手动确认重复创建/覆盖风险并解锁重试，请确保服务端无重复记录。"
        state = .unknown(info)
        if let stamp, let submitted = lastSubmittedPayload {
            tracker?.recordUnknownSave(
                stamp: stamp,
                mode: mode,
                editingID: editingID,
                cloneSourceID: cloneSourceID,
                baselineIDs: baselineIDs,
                baselineSubscription: baselineSubscription,
                submittedPayload: submitted,
                info: info
            )
        }
    }

    private func normalizedOptionalDate(_ value: String?) -> String? {
        guard let v = value?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty else {
            return nil
        }
        return String(v.prefix(10))
    }

    private func amountsMatch(_ lhs: Double?, _ rhs: Double?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil): return true
        case (let a?, let b?): return abs(a - b) < 0.005
        default: return false
        }
    }

    private func matchesAllPayloadFields(_ sub: Subscription, _ payload: SubscriptionWritePayload) -> Bool {
        guard sub.name.trimmingCharacters(in: .whitespacesAndNewlines) == payload.name.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        guard sub.subscriptionMode == payload.subscriptionMode else { return false }
        guard sub.customType.trimmingCharacters(in: .whitespacesAndNewlines) == payload.customType.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        guard sub.category.trimmingCharacters(in: .whitespacesAndNewlines) == payload.category.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        guard normalizedOptionalDate(sub.startDate) == normalizedOptionalDate(payload.startDate) else { return false }
        let subExpiryOpt: String? = sub.expiryDate.isEmpty ? nil : sub.expiryDate
        guard normalizedOptionalDate(subExpiryOpt) == normalizedOptionalDate(payload.expiryDate) else { return false }
        let isRecurringPayload = payload.subscriptionMode != "once" && payload.subscriptionMode != "lifetime"
        if isRecurringPayload {
            guard sub.periodValue == (payload.periodValue ?? sub.periodValue),
                  sub.periodUnit == (payload.periodUnit ?? sub.periodUnit) else { return false }
        }
        if payload.subscriptionMode == "once" {
            guard sub.expiryAction == payload.expiryAction else { return false }
        }
        let expectedEndOfMonth = payload.useLunar ? false : payload.endOfMonth
        guard sub.endOfMonth == expectedEndOfMonth else { return false }
        guard sub.notes.trimmingCharacters(in: .whitespacesAndNewlines) == payload.notes.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        guard amountsMatch(sub.amount, payload.amount) else { return false }
        guard sub.currency.uppercased() == payload.currency.uppercased() else { return false }
        guard sub.isActive == payload.isActive else { return false }
        guard sub.autoRenew == payload.autoRenew else { return false }
        guard sub.useLunar == payload.useLunar else { return false }
        guard PendingUnknownWriteTracker.normalizedRulesSignature(sub.reminderRules) == PendingUnknownWriteTracker.normalizedRulesSignature(payload.reminderRules) else { return false }
        return true
    }

    private func matchesBaseline(_ sub: Subscription, _ baseline: Subscription) -> Bool {
        guard sub.name.trimmingCharacters(in: .whitespacesAndNewlines) == baseline.name.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        guard sub.subscriptionMode == baseline.subscriptionMode else { return false }
        guard sub.customType.trimmingCharacters(in: .whitespacesAndNewlines) == baseline.customType.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        guard sub.category.trimmingCharacters(in: .whitespacesAndNewlines) == baseline.category.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        guard normalizedOptionalDate(sub.startDate) == normalizedOptionalDate(baseline.startDate) else { return false }
        guard sub.expiryDate.prefix(10) == baseline.expiryDate.prefix(10) else { return false }
        guard sub.periodValue == baseline.periodValue && sub.periodUnit == baseline.periodUnit else { return false }
        guard sub.endOfMonth == baseline.endOfMonth else { return false }
        guard sub.notes.trimmingCharacters(in: .whitespacesAndNewlines) == baseline.notes.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        guard amountsMatch(sub.amount, baseline.amount) else { return false }
        guard sub.currency.uppercased() == baseline.currency.uppercased() else { return false }
        guard sub.isActive == baseline.isActive else { return false }
        guard sub.autoRenew == baseline.autoRenew else { return false }
        guard sub.useLunar == baseline.useLunar else { return false }
        guard PendingUnknownWriteTracker.normalizedRulesSignature(sub.reminderRules) == PendingUnknownWriteTracker.normalizedRulesSignature(baseline.reminderRules) else { return false }
        return true
    }
}
