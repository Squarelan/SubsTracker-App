import XCTest
@testable import SubsTrackerCore

final class LegacyMigrationTests: XCTestCase {
    private func makeDefaults(_ suffix: String) -> UserDefaults {
        let name = "dev.sqdevs.substracker.migration.\(suffix).\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: name)!
        ud.removePersistentDomain(forName: name)
        return ud
    }

    private func encodeProfiles(_ profiles: [ServerProfile]) -> String {
        let data = try! JSONEncoder().encode(profiles)
        return String(data: data, encoding: .utf8)!
    }

    func testCleanInstallMarksJournalWithoutModifyingState() {
        let legacy = makeDefaults("clean-legacy")
        let target = makeDefaults("clean-target")
        let profileStore = ProfileStore(defaults: target, namespace: "ns")
        let creds = InMemoryCredentialStore()
        let legacyKC = InMemoryLegacyKeychainAdapter()

        let coord = LegacyMigrationCoordinator(
            legacyDefaults: legacy,
            targetDefaults: target,
            targetNamespace: "ns",
            profileStore: profileStore,
            credentialStore: creds,
            legacyKeychain: legacyKC
        )

        XCTAssertEqual(coord.runIfNeeded(), .notNeeded)
        XCTAssertEqual(coord.readJournal()?.status, "completed")
        XCTAssertTrue(profileStore.loadProfiles().isEmpty)
        XCTAssertEqual(coord.runIfNeeded(), .alreadyCompleted)
    }

    func testSameTeamUpgradeMigratesLockFirstProfilesTokensPrefsAndIsIdempotent() throws {
        let legacy = makeDefaults("same-legacy")
        let target = makeDefaults("same-target")
        let profileStore = ProfileStore(defaults: target, namespace: "ns")
        let creds = InMemoryCredentialStore()

        let p1 = ServerProfile(id: "srv-legacy-1", name: "家庭", baseUrl: "https://home.example.com", username: "admin")
        let p2 = ServerProfile(id: "srv-legacy-2", name: "工作", baseUrl: "https://work.example.com", username: "ops")
        legacy.set(true, forKey: "flutter.subs_biometric_lock_enabled")
        legacy.set(encodeProfiles([p1, p2]), forKey: "flutter.subs_server_profiles_v1")
        legacy.set("srv-legacy-2", forKey: "flutter.subs_active_server_id_v1")
        legacy.set(true, forKey: "flutter.subs_local_notifications_enabled")
        legacy.set("dark", forKey: "flutter.subs_theme_mode")

        let legacyKC = InMemoryLegacyKeychainAdapter(
            tokens: ["srv-legacy-1": "tok-1", "srv-legacy-2": "tok-2"],
            expires: ["srv-legacy-1": "2027-06-01T00:00:00Z", "srv-legacy-2": "2027-07-01T00:00:00Z"]
        )

        let coord = LegacyMigrationCoordinator(
            legacyDefaults: legacy,
            targetDefaults: target,
            targetNamespace: "ns",
            profileStore: profileStore,
            credentialStore: creds,
            legacyKeychain: legacyKC
        )

        let outcome = coord.runIfNeeded()
        XCTAssertEqual(outcome, .migrated(profileCount: 2, tokenCount: 2, biometricLockEnabled: true))
        XCTAssertTrue(target.bool(forKey: LegacyMigrationCoordinator.targetBiometricLockKey))
        XCTAssertEqual(profileStore.loadProfiles().map(\.id), ["srv-legacy-1", "srv-legacy-2"])
        XCTAssertEqual(profileStore.activeServerID(), "srv-legacy-2")
        XCTAssertEqual(try creds.readSession(serverID: "srv-legacy-1")?.token, "tok-1")
        XCTAssertEqual(try creds.readSession(serverID: "srv-legacy-2")?.token, "tok-2")

        // Ensure tokens NEVER land in UserDefaults
        let dumpedValues = target.dictionaryRepresentation().values.map { "\($0)" }.joined(separator: " ")
        XCTAssertFalse(dumpedValues.contains("tok-1"))
        XCTAssertFalse(dumpedValues.contains("tok-2"))

        // Legacy source remains read-only
        XCTAssertNotNil(legacy.object(forKey: "flutter.subs_server_profiles_v1"))

        // Second run is strictly idempotent
        XCTAssertEqual(coord.runIfNeeded(), .alreadyCompleted)
        XCTAssertEqual(profileStore.loadProfiles().count, 2)
    }

    func testDifferentTeamUnreadableKeychainPromptsReloginSafely() {
        let legacy = makeDefaults("diff-legacy")
        let target = makeDefaults("diff-target")
        let profileStore = ProfileStore(defaults: target, namespace: "ns")
        let creds = InMemoryCredentialStore()

        let p1 = ServerProfile(id: "srv-1", name: "主实例", baseUrl: "https://main.example.com", username: "admin")
        legacy.set(encodeProfiles([p1]), forKey: "flutter.subs_server_profiles_v1")
        legacy.set("srv-1", forKey: "flutter.subs_active_server_id_v1")
        let legacyKC = InMemoryLegacyKeychainAdapter(tokens: ["srv-1": "secret"])
        legacyKC.setSimulatedReadError(.unexpectedStatus(-25308))

        let coord = LegacyMigrationCoordinator(
            legacyDefaults: legacy,
            targetDefaults: target,
            targetNamespace: "ns",
            profileStore: profileStore,
            credentialStore: creds,
            legacyKeychain: legacyKC
        )

        let res = coord.runIfNeeded()
        if case .migratedRequiresRelogin(let count, _, let reason) = res {
            XCTAssertEqual(count, 1)
            XCTAssertTrue(reason.contains("重新登录"))
        } else {
            XCTFail("Expected migratedRequiresRelogin, got \(res)")
        }
        XCTAssertEqual(profileStore.loadProfiles().count, 1)
        XCTAssertNil(try? creds.readSession(serverID: "srv-1"))
        XCTAssertEqual(coord.readJournal()?.status, "completed_relogin_required")
    }

    func testLockedKeychainDefersMigrationAndSucceedsAfterUnlock() throws {
        let legacy = makeDefaults("lock-legacy")
        let target = makeDefaults("lock-target")
        let profileStore = ProfileStore(defaults: target, namespace: "ns")
        let creds = InMemoryCredentialStore()

        let p1 = ServerProfile(id: "srv-1", name: "家庭", baseUrl: "https://home.example.com", username: "admin")
        legacy.set(true, forKey: "flutter.subs_biometric_lock_enabled")
        legacy.set(encodeProfiles([p1]), forKey: "flutter.subs_server_profiles_v1")
        let legacyKC = InMemoryLegacyKeychainAdapter(tokens: ["srv-1": "tok-unlock"])
        legacyKC.setSimulatedReadError(.interactionNotAllowed)

        let coord = LegacyMigrationCoordinator(
            legacyDefaults: legacy,
            targetDefaults: target,
            targetNamespace: "ns",
            profileStore: profileStore,
            credentialStore: creds,
            legacyKeychain: legacyKC
        )

        XCTAssertEqual(coord.runIfNeeded(), .deferredKeychainLocked(biometricLockEnabled: true))
        // Biometric lock migrated FIRST even while Keychain is locked
        XCTAssertTrue(target.bool(forKey: LegacyMigrationCoordinator.targetBiometricLockKey))
        // Journal NOT marked completed yet
        XCTAssertNil(coord.readJournal())

        // After device unlocks, retry succeeds cleanly
        legacyKC.setSimulatedReadError(nil)
        XCTAssertEqual(coord.runIfNeeded(), .migrated(profileCount: 1, tokenCount: 1, biometricLockEnabled: true))
        XCTAssertEqual(try creds.readSession(serverID: "srv-1")?.token, "tok-unlock")
    }

    func testInterruptedMidMigrationRestartIsIdempotent() throws {
        let legacy = makeDefaults("int-legacy")
        let target = makeDefaults("int-target")
        let profileStore = ProfileStore(defaults: target, namespace: "ns")
        let creds = InMemoryCredentialStore()

        let p1 = ServerProfile(id: "srv-1", name: "A", baseUrl: "https://a.example.com", username: "u1")
        let p2 = ServerProfile(id: "srv-2", name: "B", baseUrl: "https://b.example.com", username: "u2")
        // Simulate partial write before crash (p1 already persisted, journal still absent)
        profileStore.saveProfiles([p1])

        legacy.set(encodeProfiles([p1, p2]), forKey: "flutter.subs_server_profiles_v1")
        legacy.set("srv-2", forKey: "flutter.subs_active_server_id_v1")
        let legacyKC = InMemoryLegacyKeychainAdapter(tokens: ["srv-1": "t1", "srv-2": "t2"])

        let coord = LegacyMigrationCoordinator(
            legacyDefaults: legacy,
            targetDefaults: target,
            targetNamespace: "ns",
            profileStore: profileStore,
            credentialStore: creds,
            legacyKeychain: legacyKC
        )

        XCTAssertEqual(coord.runIfNeeded(), .migrated(profileCount: 2, tokenCount: 2, biometricLockEnabled: false))
        XCTAssertEqual(profileStore.loadProfiles().map(\.id), ["srv-1", "srv-2"])
        XCTAssertEqual(profileStore.activeServerID(), "srv-2")
        XCTAssertEqual(try creds.readSession(serverID: "srv-1")?.token, "t1")
        XCTAssertEqual(try creds.readSession(serverID: "srv-2")?.token, "t2")
    }

    func testCorruptedCacheDiscardedAndRevocationPreventsRollbackResurrection() async throws {
        let legacy = makeDefaults("rev-legacy")
        let target = makeDefaults("rev-target")
        let profileStore = ProfileStore(defaults: target, namespace: "ns")
        let creds = InMemoryCredentialStore()
        let snapshots = SnapshotStore(defaults: target, namespace: "ns")

        let p1 = ServerProfile(id: "srv-rev", name: "旧实例", baseUrl: "https://rev.fixture.invalid", username: "admin")
        legacy.set(encodeProfiles([p1]), forKey: "flutter.subs_server_profiles_v1")
        legacy.set("{broken-json", forKey: "flutter.cache_bootstrap_srv-rev")
        legacy.set("bad-ts", forKey: "flutter.cache_dashboard_srv-rev")

        let legacyKC = InMemoryLegacyKeychainAdapter(tokens: ["srv-rev": "old-tok"])
        let mig = LegacyMigrationCoordinator(
            legacyDefaults: legacy,
            targetDefaults: target,
            targetNamespace: "ns",
            profileStore: profileStore,
            credentialStore: creds,
            legacyKeychain: legacyKC
        )

        let res = mig.runIfNeeded()
        XCTAssertEqual(res, .migrated(profileCount: 1, tokenCount: 1, biometricLockEnabled: false))
        // Corrupted legacy cache must NOT be copied into target SnapshotStore
        XCTAssertNil(snapshots.loadBootstrap(serverID: "srv-rev"))

        // Explicit logout must revoke legacy credentials & legacy caches
        StubURLProtocol.setHandler { req in
            let http = HTTPURLResponse(url: req.url ?? URL(string: "https://rev.fixture.invalid")!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (http, Data(#"{"success":true}"#.utf8))
        }
        let coordinator = SessionCoordinator(
            profileStore: profileStore,
            credentialStore: creds,
            snapshotStore: snapshots,
            authRepository: AuthRepository(session: StubURLProtocol.makeSession()),
            urlSession: StubURLProtocol.makeSession(),
            legacyRevoker: mig
        )
        await coordinator.restoreSession()
        await coordinator.logout()

        XCTAssertTrue(legacyKC.revokedServerIDs.contains("srv-rev"))
        XCTAssertNil(try legacyKC.readToken(serverID: "srv-rev"))
        XCTAssertNil(legacy.object(forKey: "flutter.cache_bootstrap_srv-rev"))
        XCTAssertNil(legacy.object(forKey: "flutter.cache_dashboard_srv-rev"))
    }
}
