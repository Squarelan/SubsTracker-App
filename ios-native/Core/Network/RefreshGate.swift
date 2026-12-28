import Foundation

/// Single-flight gate ensuring concurrent near-expiry requests trigger at most one refresh per session.
public actor RefreshGate {
    private var inFlight: Task<AuthSession?, Never>?

    public init() {}

    public func run(_ operation: @escaping @Sendable () async -> AuthSession?) async -> AuthSession? {
        if let existing = inFlight {
            return await existing.value
        }
        let task = Task<AuthSession?, Never> {
            await operation()
        }
        inFlight = task
        let result = await task.value
        inFlight = nil
        return result
    }
}
