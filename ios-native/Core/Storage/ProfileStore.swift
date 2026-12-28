import Foundation

public final class ProfileStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let namespace: String

    private var profilesKey: String { "\(namespace).profiles_v1" }
    private var activeIDKey: String { "\(namespace).active_server_id_v1" }

    public init(defaults: UserDefaults = .standard, namespace: String) {
        self.defaults = defaults
        self.namespace = namespace
    }

    public func loadProfiles() -> [ServerProfile] {
        guard let data = defaults.data(forKey: profilesKey),
              let decoded = try? JSONDecoder().decode([ServerProfile].self, from: data) else {
            return []
        }
        return decoded.filter { !$0.id.isEmpty && !$0.baseUrl.isEmpty }
    }

    public func saveProfiles(_ profiles: [ServerProfile]) {
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: profilesKey)
        }
    }

    public func activeServerID() -> String? {
        let raw = defaults.string(forKey: activeIDKey)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (raw?.isEmpty == false) ? raw : nil
    }

    public func setActiveServerID(_ serverID: String?) {
        if let serverID, !serverID.isEmpty {
            defaults.set(serverID, forKey: activeIDKey)
        } else {
            defaults.removeObject(forKey: activeIDKey)
        }
    }

    public func upsert(_ profile: ServerProfile) {
        var list = loadProfiles()
        if let idx = list.firstIndex(where: { $0.id == profile.id }) {
            list[idx] = profile
        } else {
            list.append(profile)
        }
        saveProfiles(list)
    }

    public func delete(serverID: String) {
        let remaining = loadProfiles().filter { $0.id != serverID }
        saveProfiles(remaining)
        if activeServerID() == serverID {
            setActiveServerID(remaining.first?.id)
        }
    }
}
