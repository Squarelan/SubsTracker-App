import Foundation
import LocalAuthentication

public enum BiometricResult: Equatable, Sendable {
    case success
    case cancelled(String)
    case unavailable(String)
    case failed(String)
}

public protocol BiometricAuthAdapter: Sendable {
    func isAvailable() -> Bool
    func authenticate(reason: String) async -> BiometricResult
}

public struct SystemBiometricAdapter: BiometricAuthAdapter {
    public init() {}

    public func isAvailable() -> Bool {
        let context = LAContext()
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    public func authenticate(reason: String) async -> BiometricResult {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return .unavailable("当前设备未配置生物识别或锁屏密码")
        }
        return await withCheckedContinuation { continuation in
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, err in
                if ok {
                    continuation.resume(returning: .success)
                } else if let laError = err as? LAError,
                          laError.code == .userCancel || laError.code == .systemCancel || laError.code == .appCancel {
                    continuation.resume(returning: .cancelled("身份验证已取消，请重试"))
                } else {
                    continuation.resume(returning: .failed("身份验证未通过，请重试"))
                }
            }
        }
    }
}

public struct FakeBiometricAdapter: BiometricAuthAdapter {
    public var available: Bool
    public var result: BiometricResult

    public init(available: Bool = true, result: BiometricResult = .success) {
        self.available = available
        self.result = result
    }

    public func isAvailable() -> Bool { available }
    public func authenticate(reason: String) async -> BiometricResult { result }
}
