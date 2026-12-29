import Foundation
import Security

public protocol LegacyCredentialRevoking: Sendable {
    func revokeLegacyCredentials(serverID: String)
}

public protocol LegacyKeychainAdapter: Sendable {
    func readToken(serverID: String) throws -> String?
    func readExpires(serverID: String) throws -> String?
    func revokeCredentials(serverID: String) throws
}

public final class InMemoryLegacyKeychainAdapter: LegacyKeychainAdapter, @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [String: String]
    private var expires: [String: String]
    private var simulatedReadError: CredentialError?
    public private(set) var revokedServerIDs: [String] = []

    public init(tokens: [String: String] = [:], expires: [String: String] = [:]) {
        self.tokens = tokens
        self.expires = expires
    }

    public func setSimulatedReadError(_ error: CredentialError?) {
        lock.lock()
        simulatedReadError = error
        lock.unlock()
    }

    public func readToken(serverID: String) throws -> String? {
        lock.lock()
        defer { lock.unlock() }
        if let simulatedReadError { throw simulatedReadError }
        return tokens[serverID]
    }

    public func readExpires(serverID: String) throws -> String? {
        lock.lock()
        defer { lock.unlock() }
        if let simulatedReadError { throw simulatedReadError }
        return expires[serverID]
    }

    public func revokeCredentials(serverID: String) throws {
        lock.lock()
        tokens.removeValue(forKey: serverID)
        expires.removeValue(forKey: serverID)
        revokedServerIDs.append(serverID)
        lock.unlock()
    }
}

/// Read-only query / targeted revocation adapter for legacy `flutter_secure_storage` entries.
/// Only instantiate with production identity after confirming signing team & access group.
public final class SystemLegacyKeychainAdapter: LegacyKeychainAdapter, @unchecked Sendable {
    private let service: String
    private let accessGroup: String?

    public init(service: String = "flutter_secure_storage_service", accessGroup: String? = nil) {
        self.service = service
        self.accessGroup = accessGroup
    }

    private func baseQuery(account: String) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        if let accessGroup, !accessGroup.isEmpty {
            q[kSecAttrAccessGroup as String] = accessGroup
        }
        return q
    }

    private func readString(account: String) throws -> String? {
        var q = baseQuery(account: account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        if status == errSecInteractionNotAllowed { throw CredentialError.interactionNotAllowed }
        guard status == errSecSuccess else { throw CredentialError.unexpectedStatus(status) }
        guard let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func readToken(serverID: String) throws -> String? {
        try readString(account: "\(LegacyReader.keychainTokenPrefix)\(serverID)")
    }

    public func readExpires(serverID: String) throws -> String? {
        try readString(account: "\(LegacyReader.keychainExpiresPrefix)\(serverID)")
    }

    public func revokeCredentials(serverID: String) throws {
        for prefix in [LegacyReader.keychainTokenPrefix, LegacyReader.keychainExpiresPrefix] {
            let status = SecItemDelete(baseQuery(account: "\(prefix)\(serverID)") as CFDictionary)
            if status != errSecSuccess && status != errSecItemNotFound {
                throw CredentialError.unexpectedStatus(status)
            }
        }
    }
}

public enum LegacyMigrationOutcome: Equatable, Sendable {
    case alreadyCompleted
    case notNeeded
    case migrated(profileCount: Int, tokenCount: Int, biometricLockEnabled: Bool)
    case migratedRequiresRelogin(profileCount: Int, biometricLockEnabled: Bool, reason: String)
    case deferredKeychainLocked(biometricLockEnabled: Bool)
}

/// Idempotent, read-source-only upgrade coordinator from legacy Flutter IPA storage.
/// Sequence: check journal -> migrate biometric lock FIRST -> read legacy keys ->
/// stage & verify counts/IDs -> persist profiles/tokens/prefs -> flip active pointer -> write journal.
public final class LegacyMigrationCoordinator: LegacyCredentialRevoking, @unchecked Sendable {
    public static let targetBiometricLockKey = "subs_native_biometric_lock_enabled"
    public static let targetLocalNotifyKey = "subs_native_local_notifications_enabled"
    public static let targetThemeModeKey = "subs_native_migrated_theme_mode"
    public static let targetThemePresetKey = "subs_native_migrated_theme_preset"
    public static let targetNavigationKey = "subs_native_migrated_navigation_v1"
    public static let targetNavigationPresetKey = "subs_native_migrated_navigation_preset_v1"

    private let legacyDefaults: UserDefaults
    private let targetDefaults: UserDefaults
    private let targetNamespace: String
    private let profileStore: ProfileStore
    private let credentialStore: CredentialStore
    private let legacyKeychain: LegacyKeychainAdapter
    private let nowProvider: @Sendable () -> Date

    private var journalKey: String { "\(targetNamespace).migration_journal_v1" }

    public init(
        legacyDefaults: UserDefaults = .standard,
        targetDefaults: UserDefaults = .standard,
        targetNamespace: String,
        profileStore: ProfileStore,
        credentialStore: CredentialStore,
        legacyKeychain: LegacyKeychainAdapter,
        nowProvider: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.legacyDefaults = legacyDefaults
        self.targetDefaults = targetDefaults
        self.targetNamespace = targetNamespace
        self.profileStore = profileStore
        self.credentialStore = credentialStore
        self.legacyKeychain = legacyKeychain
        self.nowProvider = nowProvider
    }

    public func readJournal() -> MigrationJournal? {
        guard let data = targetDefaults.data(forKey: journalKey) else { return nil }
        return try? JSONDecoder().decode(MigrationJournal.self, from: data)
    }

    private func writeJournal(_ journal: MigrationJournal) {
        if let data = try? JSONEncoder().encode(journal) {
            targetDefaults.set(data, forKey: journalKey)
        }
    }

    private func readLegacyObject(for key: String) -> Any? {
        if let prefixed = legacyDefaults.object(forKey: "flutter.\(key)") {
            return prefixed
        }
        return legacyDefaults.object(forKey: key)
    }

    private func readLegacyBool(for key: String) -> Bool? {
        guard let raw = readLegacyObject(for: key) else { return nil }
        if let b = raw as? Bool { return b }
        if let n = raw as? NSNumber { return n.boolValue }
        if let s = raw as? String { return s.lowercased() == "true" || s == "1" }
        return nil
    }

    private func readLegacyString(for key: String) -> String? {
        guard let raw = readLegacyObject(for: key) else { return nil }
        if let s = raw as? String { return s }
        if let d = raw as? Data { return String(data: d, encoding: .utf8) }
        return nil
    }

    private func hasAnyLegacyData() -> Bool {
        LegacyReader.sharedPreferencesKeys.contains { readLegacyObject(for: $0) != nil }
    }

    @discardableResult
    public func runIfNeeded() -> LegacyMigrationOutcome {
        if let journal = readJournal(),
           journal.version >= MigrationJournal.currentVersion,
           journal.status == "completed" || journal.status == "completed_relogin_required" {
            return .alreadyCompleted
        }

        // Step 1: Always migrate biometric lock FIRST so content is never exposed unlocked.
        let migratedLock = readLegacyBool(for: "subs_biometric_lock_enabled") ?? targetDefaults.bool(forKey: Self.targetBiometricLockKey)
        if readLegacyBool(for: "subs_biometric_lock_enabled") != nil {
            targetDefaults.set(migratedLock, forKey: Self.targetBiometricLockKey)
        }

        // Step 2: Detect clean install (no legacy keys present).
        guard hasAnyLegacyData() else {
            writeJournal(MigrationJournal(version: MigrationJournal.currentVersion, migratedAt: nowProvider(), status: "completed"))
            return .notNeeded
        }

        // Step 3: Stage & parse profiles preserving original IDs.
        let stagedProfiles = parseLegacyProfiles()
        let legacyActiveID = readLegacyString(for: "subs_active_server_id_v1")?.trimmingCharacters(in: .whitespacesAndNewlines)

        // Step 4: Stage credentials from legacy Keychain (never copy tokens into UserDefaults).
        var stagedSessions: [String: AuthSession] = [:]
        var keychainFailureReason: String?
        for profile in stagedProfiles {
            do {
                if let rawToken = try legacyKeychain.readToken(serverID: profile.id),
                   !rawToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let rawExpires = try legacyKeychain.readExpires(serverID: profile.id)
                    let expiresAt = rawExpires.flatMap { DateParsing.parseISO8601($0) }
                        ?? nowProvider().addingTimeInterval(30 * 86400)
                    let ttl = max(0, Int(expiresAt.timeIntervalSince(nowProvider())))
                    stagedSessions[profile.id] = AuthSession(token: rawToken, expiresAt: expiresAt, expiresInSeconds: ttl)
                }
            } catch CredentialError.interactionNotAllowed {
                // Keychain temporarily locked: NEVER treat as logged out or mark completed.
                return .deferredKeychainLocked(biometricLockEnabled: migratedLock)
            } catch CredentialError.unexpectedStatus(let status) {
                keychainFailureReason = "钥匙串访问受限 (OSStatus \(status))，请重新登录"
                break
            } catch {
                keychainFailureReason = "无法读取旧版凭据，请重新登录"
                break
            }
        }

        // Step 5: Verify staged IDs & commit profiles/preferences (legacy source stays read-only).
        var merged = profileStore.loadProfiles()
        var existingIDs = Set(merged.map(\.id))
        for profile in stagedProfiles where !existingIDs.contains(profile.id) {
            merged.append(profile)
            existingIDs.insert(profile.id)
        }
        if !merged.isEmpty {
            profileStore.saveProfiles(merged)
        }

        migrateNonSensitivePreferences()

        // Never trust corrupted or ambiguous legacy bootstrap/dashboard caches.
        let verifiedIDs = Set(merged.map(\.id))
        if let active = legacyActiveID, !active.isEmpty, verifiedIDs.contains(active) {
            profileStore.setActiveServerID(active)
        } else if profileStore.activeServerID() == nil, let firstID = stagedProfiles.first?.id {
            profileStore.setActiveServerID(firstID)
        }

        if let reason = keychainFailureReason {
            writeJournal(MigrationJournal(version: MigrationJournal.currentVersion, migratedAt: nowProvider(), status: "completed_relogin_required"))
            return .migratedRequiresRelogin(
                profileCount: stagedProfiles.count,
                biometricLockEnabled: migratedLock,
                reason: reason
            )
        }

        var writtenTokenCount = 0
        for (serverID, session) in stagedSessions where verifiedIDs.contains(serverID) {
            do {
                try credentialStore.saveSession(serverID: serverID, session: session)
                writtenTokenCount += 1
            } catch CredentialError.interactionNotAllowed {
                return .deferredKeychainLocked(biometricLockEnabled: migratedLock)
            } catch {
                writeJournal(MigrationJournal(version: MigrationJournal.currentVersion, migratedAt: nowProvider(), status: "completed_relogin_required"))
                return .migratedRequiresRelogin(
                    profileCount: stagedProfiles.count,
                    biometricLockEnabled: migratedLock,
                    reason: "写入新钥匙串失败，请重新登录"
                )
            }
        }

        // Step 6: Flip journal ONLY after counts/IDs and credentials are verified.
        writeJournal(MigrationJournal(version: MigrationJournal.currentVersion, migratedAt: nowProvider(), status: "completed"))
        return .migrated(
            profileCount: stagedProfiles.count,
            tokenCount: writtenTokenCount,
            biometricLockEnabled: migratedLock
        )
    }

    /// Explicitly revokes legacy credentials and legacy sensitive caches on logout, server removal,
    /// or password change so rolling back cannot resurrect revoked sessions.
    public func revokeLegacyCredentials(serverID: String) {
        try? legacyKeychain.revokeCredentials(serverID: serverID)
        let cacheKeys = [
            "cache_bootstrap_\(serverID)",
            "cache_bootstrap_ts_\(serverID)",
            "cache_dashboard_\(serverID)",
            "cache_dashboard_ts_\(serverID)"
        ]
        for key in cacheKeys {
            legacyDefaults.removeObject(forKey: key)
            legacyDefaults.removeObject(forKey: "flutter.\(key)")
        }
    }

    private func parseLegacyProfiles() -> [ServerProfile] {
        guard let raw = readLegacyString(for: "subs_server_profiles_v1"),
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([ServerProfile].self, from: data) else {
            return []
        }
        var seen = Set<String>()
        var result: [ServerProfile] = []
        for item in decoded {
            let trimmedID = item.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedID.isEmpty, item.isValidServerURL, !seen.contains(trimmedID) else { continue }
            seen.insert(trimmedID)
            result.append(ServerProfile(
                id: trimmedID,
                name: item.name,
                baseUrl: item.baseUrl,
                username: item.username,
                lastSyncedAt: item.lastSyncedAt
            ))
        }
        return result
    }

    private func migrateNonSensitivePreferences() {
        if let notify = readLegacyBool(for: "subs_local_notifications_enabled") {
            targetDefaults.set(notify, forKey: Self.targetLocalNotifyKey)
        }
        if let mode = readLegacyString(for: "subs_theme_mode"), !mode.isEmpty {
            targetDefaults.set(mode, forKey: Self.targetThemeModeKey)
        }
        if let preset = readLegacyString(for: "subs_theme_preset"), !preset.isEmpty {
            targetDefaults.set(preset, forKey: Self.targetThemePresetKey)
        }
        if let nav = readLegacyString(for: "subs_navigation_v1"), !nav.isEmpty {
            targetDefaults.set(nav, forKey: Self.targetNavigationKey)
        }
        if let navPreset = readLegacyString(for: "subs_navigation_saved_preset_v1"), !navPreset.isEmpty {
            targetDefaults.set(navPreset, forKey: Self.targetNavigationPresetKey)
        }
    }
}
