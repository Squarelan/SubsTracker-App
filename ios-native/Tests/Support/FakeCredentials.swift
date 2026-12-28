import Foundation

final class FakeCredentials: @unchecked Sendable {
    private var tokens: [String: (token: String, expiresAt: Date)] = [:]
    var simulateLocked = false

    func save(serverID: String, token: String, expiresAt: Date) {
        tokens[serverID] = (token, expiresAt)
    }

    func read(serverID: String) throws -> (token: String, expiresAt: Date)? {
        if simulateLocked {
            throw NSError(domain: "FakeKeychain", code: -25308)
        }
        return tokens[serverID]
    }

    func clear(serverID: String) {
        tokens.removeValue(forKey: serverID)
    }
}
