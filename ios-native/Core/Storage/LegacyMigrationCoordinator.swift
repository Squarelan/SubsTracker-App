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
/// Sequence: check journal -> migrate biometric lock FIRST (native-existing-wins) -> read legacy keys ->
/// stage & verify counts/IDs -> persist profiles/tokens/live-schema prefs -> flip active pointer -> write journal.
public final class LegacyMigrationCoordinator: LegacyCredentialRevoking, @unchecked Sendable {
    public static let targetBiometricLockKey = "subs_native_biometric_lock_enabled"
    public static let targetNavPrefsKey = "subs_native_nav_prefs_v1"

    public static func localNotifyEnabledKey(namespace: String) -> String {
        "\(namespace).local_notifications_enabled"
    }

    private let legacyDefaults: UserDefaults
    private let targetDefaults: UserDefaults
    private let targetNamespace: String
    private let profileStore: ProfileStore
    private let credentialStore: CredentialStore
    private let legacyKeychain: LegacyKeychainAdapter
    private let nowProvider: @Sendable () -> Date

    private var journalKey: String { "\(targetNamespace).migration_journal_v1" }
    private var targetLocalNotifyKey: String { Self.localNotifyEnabledKey(namespace: targetNamespace) }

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

        // Step 1: Always migrate biometric lock FIRST (native-existing-wins) so content is never exposed unlocked.
        if targetDefaults.object(forKey: Self.targetBiometricLockKey) == nil,
           let legacyLock = readLegacyBool(for: "subs_biometric_lock_enabled") {
            targetDefaults.set(legacyLock, forKey: Self.targetBiometricLockKey)
        }
        let effectiveLock = targetDefaults.bool(forKey: Self.targetBiometricLockKey)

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
                // Keychain temporarily locked: NEVER treat as logged out, clear legacy, or mark completed.
                return .deferredKeychainLocked(biometricLockEnabled: effectiveLock)
            } catch CredentialError.unexpectedStatus(let status) {
                keychainFailureReason = "钥匙串访问受限 (OSStatus \(status))，请重新登录"
                break
            } catch {
                keychainFailureReason = "无法读取旧版凭据，请重新登录"
                break
            }
        }

        // Step 5: Verify staged IDs & commit profiles + live-schema preferences (legacy source stays read-only).
        var merged = profileStore.loadProfiles()
        var existingIDs = Set(merged.map(\.id))
        for profile in stagedProfiles where !existingIDs.contains(profile.id) {
            merged.append(profile)
            existingIDs.insert(profile.id)
        }
        if !merged.isEmpty {
            profileStore.saveProfiles(merged)
        }

        migrateLivePreferences()

        // Never trust corrupted or ambiguous legacy bootstrap/dashboard caches.
        let verifiedIDs = Set(merged.map(\.id))
        if profileStore.activeServerID() == nil {
            if let active = legacyActiveID, !active.isEmpty, verifiedIDs.contains(active) {
                profileStore.setActiveServerID(active)
            } else if let firstID = stagedProfiles.first?.id {
                profileStore.setActiveServerID(firstID)
            }
        }

        if let reason = keychainFailureReason {
            writeJournal(MigrationJournal(version: MigrationJournal.currentVersion, migratedAt: nowProvider(), status: "completed_relogin_required"))
            return .migratedRequiresRelogin(
                profileCount: stagedProfiles.count,
                biometricLockEnabled: effectiveLock,
                reason: reason
            )
        }

        var writtenTokenCount = 0
        for (serverID, session) in stagedSessions where verifiedIDs.contains(serverID) {
            do {
                if try credentialStore.readSession(serverID: serverID) == nil {
                    try credentialStore.saveSession(serverID: serverID, session: session)
                    writtenTokenCount += 1
                }
            } catch CredentialError.interactionNotAllowed {
                return .deferredKeychainLocked(biometricLockEnabled: effectiveLock)
            } catch {
                writeJournal(MigrationJournal(version: MigrationJournal.currentVersion, migratedAt: nowProvider(), status: "completed_relogin_required"))
                return .migratedRequiresRelogin(
                    profileCount: stagedProfiles.count,
                    biometricLockEnabled: effectiveLock,
                    reason: "写入新钥匙串失败，请重新登录"
                )
            }
        }

        // Step 6: Flip journal ONLY after counts/IDs and credentials are verified.
        writeJournal(MigrationJournal(version: MigrationJournal.currentVersion, migratedAt: nowProvider(), status: "completed"))
        return .migrated(
            profileCount: stagedProfiles.count,
            tokenCount: writtenTokenCount,
            biometricLockEnabled: effectiveLock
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

    /// Converts legacy Flutter preferences directly into the live native storage schema.
    /// Existing native values ALWAYS win so migration re-entry never overwrites user changes.
    private func migrateLivePreferences() {
        // 1) Local notifications enabled -> exact key read by LocalNotificationReconciler.
        if targetDefaults.object(forKey: targetLocalNotifyKey) == nil,
           let notify = readLegacyBool(for: "subs_local_notifications_enabled") {
            targetDefaults.set(notify, forKey: targetLocalNotifyKey)
        }

        // 2) Theme + navigation + saved preset -> real NavigationPreferences model read by AppDependencies.
        guard targetDefaults.object(forKey: Self.targetNavPrefsKey) == nil else {
            return
        }
        let rawMode = readLegacyString(for: "subs_theme_mode")
        let rawPreset = readLegacyString(for: "subs_theme_preset")
        let rawNav = readLegacyString(for: "subs_navigation_v1")
        let rawNavPreset = readLegacyString(for: "subs_navigation_saved_preset_v1")

        guard rawMode != nil || rawPreset != nil || rawNav != nil || rawNavPreset != nil else {
            return
        }

        let themeMode = Self.mapLegacyThemeMode(rawMode)
        let palette = Self.mapLegacyPalette(rawPreset)
        let tabs = Self.mapLegacyTabs(rawNav)
        var presets: [NavigationPreset] = []
        if let convertedPreset = Self.mapLegacySavedPreset(rawNavPreset, fallbackMode: themeMode, fallbackPalette: palette) {
            presets.append(convertedPreset)
        }
        let prefs = NavigationPreferences(
            themeMode: themeMode,
            palette: palette,
            tabs: tabs,
            presets: presets
        )
        prefs.save(defaults: targetDefaults, key: Self.targetNavPrefsKey)
    }

    private static func mapLegacyThemeMode(_ raw: String?) -> AppThemeMode {
        switch raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "light": return .light
        case "dark": return .dark
        default: return .system
        }
    }

    private static func mapLegacyPalette(_ raw: String?) -> AppPalette {
        let lower = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        if lower.contains("indigo") || lower.contains("purple") { return .indigo }
        if lower.contains("emerald") || lower.contains("green") || lower.contains("teal") { return .emerald }
        if lower.contains("amber") || lower.contains("orange") || lower.contains("gold") { return .amber }
        if lower.contains("rose") || lower.contains("pink") || lower.contains("red") { return .rose }
        return .ocean
    }

    private static func mapLegacyTabs(_ rawJSON: String?) -> [TabCustomization] {
        guard let rawJSON,
              let data = rawJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else {
            return NavigationPreferences.defaultTabs
        }

        var items: [[String: Any]] = []
        if let dict = obj as? [String: Any], let arr = dict["tabs"] as? [[String: Any]] {
            items = arr
        } else if let arr = obj as? [[String: Any]] {
            items = arr
        } else if let dict = obj as? [String: Any], let arr = dict["items"] as? [[String: Any]] {
            items = arr
        }
        guard !items.isEmpty else { return NavigationPreferences.defaultTabs }

        let defaultsByID = Dictionary(uniqueKeysWithValues: NavigationPreferences.defaultTabs.map { ($0.id, $0) })
        let mapped = items.compactMap { entry -> TabCustomization? in
            let rawID = (entry["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            guard let fallback = defaultsByID[rawID] else { return nil }
            let rawTitle = (entry["title"] as? String) ?? (entry["label"] as? String) ?? fallback.title
            let trimmedTitle = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalTitle = (1...4).contains(trimmedTitle.count) ? trimmedTitle : fallback.title
            let visible = (entry["isVisible"] as? Bool)
                ?? (entry["visible"] as? Bool)
                ?? ((entry["hidden"] as? Bool).map { !$0 })
                ?? true
            return TabCustomization(id: rawID, title: finalTitle, isVisible: visible)
        }
        return NavigationPreferences.sanitizedTabs(mapped.isEmpty ? NavigationPreferences.defaultTabs : mapped)
    }

    private static func mapLegacySavedPreset(
        _ rawJSON: String?,
        fallbackMode: AppThemeMode,
        fallbackPalette: AppPalette
    ) -> NavigationPreset? {
        guard let rawJSON,
              let data = rawJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let name = ((obj["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines))
            .flatMap { $0.isEmpty ? nil : String($0.prefix(16)) } ?? "旧版预设"
        let mode = (obj["themeMode"] as? String).map(mapLegacyThemeMode) ?? fallbackMode
        let palette = (obj["palette"] as? String).map(mapLegacyPalette) ?? fallbackPalette
        let tabsData = (obj["tabs"] as? [[String: Any]]).flatMap { try? JSONSerialization.data(withJSONObject: $0) }
        let tabsStr = tabsData.flatMap { String(data: $0, encoding: .utf8) }
        let tabs = mapLegacyTabs(tabsStr ?? rawJSON)
        return NavigationPreset(
            id: (obj["id"] as? String) ?? "legacy-preset",
            name: name,
            themeMode: mode,
            palette: palette,
            tabs: tabs
        )
    }
}
