import Foundation
import Security

public enum CredentialError: Error, Equatable, Sendable {
    case interactionNotAllowed
    case unexpectedStatus(OSStatus)
    case encodingFailed
}

public protocol CredentialStore: AnyObject, Sendable {
    func readSession(serverID: String) throws -> AuthSession?
    func saveSession(serverID: String, session: AuthSession) throws
    func clearSession(serverID: String) throws
}

public final class InMemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: AuthSession] = [:]
    private var simulatedReadError: CredentialError?
    private var simulatedSaveError: CredentialError?
    private var simulatedSaveErrorServerID: String?

    public init(initial: [String: AuthSession] = [:]) {
        self.storage = initial
    }

    public func setSimulatedReadError(_ error: CredentialError?) {
        lock.lock()
        simulatedReadError = error
        lock.unlock()
    }

    public func setSimulatedSaveError(_ error: CredentialError?, forServer serverID: String? = nil) {
        lock.lock()
        simulatedSaveError = error
        simulatedSaveErrorServerID = serverID
        lock.unlock()
    }

    public func readSession(serverID: String) throws -> AuthSession? {
        lock.lock()
        defer { lock.unlock() }
        if let simulatedReadError {
            throw simulatedReadError
        }
        return storage[serverID]
    }

    public func saveSession(serverID: String, session: AuthSession) throws {
        lock.lock()
        defer { lock.unlock() }
        if let simulatedSaveError,
           simulatedSaveErrorServerID == nil || simulatedSaveErrorServerID == serverID {
            throw simulatedSaveError
        }
        storage[serverID] = session
    }

    public func clearSession(serverID: String) throws {
        lock.lock()
        storage.removeValue(forKey: serverID)
        lock.unlock()
    }
}

public final class KeychainCredentialStore: CredentialStore, @unchecked Sendable {
    private let service: String

    public init(service: String) {
        self.service = service
    }

    private func baseQuery(serverID: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "session_\(serverID)"
        ]
    }

    public func readSession(serverID: String) throws -> AuthSession? {
        var query = baseQuery(serverID: serverID)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return nil
        }
        if status == errSecInteractionNotAllowed {
            throw CredentialError.interactionNotAllowed
        }
        guard status == errSecSuccess, let data = item as? Data else {
            throw CredentialError.unexpectedStatus(status)
        }
        return try? JSONDecoder().decode(AuthSession.self, from: data)
    }

    public func saveSession(serverID: String, session: AuthSession) throws {
        let data = try JSONEncoder().encode(session)
        let query = baseQuery(serverID: serverID)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery.merge(attributes) { _, new in new }
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus != errSecSuccess {
                throw CredentialError.unexpectedStatus(addStatus)
            }
        } else if updateStatus != errSecSuccess {
            throw CredentialError.unexpectedStatus(updateStatus)
        }
    }

    public func clearSession(serverID: String) throws {
        let status = SecItemDelete(baseQuery(serverID: serverID) as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw CredentialError.unexpectedStatus(status)
        }
    }
}
