import XCTest
@testable import SubsTrackerCore

final class SettingsToolsTests: XCTestCase {
    func testChannelCatalogMatchesSpecCounts() {
        XCTAssertEqual(ChannelCatalog.all.count, 11)
        let fieldCount = ChannelCatalog.all.reduce(0) { $0 + $1.fields.count }
        XCTAssertEqual(fieldCount, 32)
        XCTAssertEqual(ChannelCatalog.allSecretKeys.count, 14)
        XCTAssertTrue(ChannelCatalog.allSecretKeys.contains("MCP_API_TOKEN"))
        XCTAssertTrue(ChannelCatalog.allSecretKeys.contains("THIRD_PARTY_API_TOKEN"))
        let bark = ChannelCatalog.descriptor(for: "bark")
        XCTAssertNotNil(bark)
        XCTAssertTrue(bark!.fields.contains(where: { $0.key == "BARK_DEEPLINK_ENABLED" && $0.kind == .boolSwitch }))
    }

    func testChannelSaveAndTestOverridesSemantics() {
        let updated = ChannelSaveBuilder.updatedEnabledNotifiers(
            current: ["bark", "telegram"],
            targetID: "webhook",
            enabled: true
        )
        XCTAssertEqual(updated, ["bark", "telegram", "webhook"])
        let disabled = ChannelSaveBuilder.updatedEnabledNotifiers(
            current: updated,
            targetID: "bark",
            enabled: false
        )
        XCTAssertEqual(disabled, ["telegram", "webhook"])

        let bark = ChannelCatalog.descriptor(for: "bark")!
        let savePayload = ChannelSaveBuilder.buildSavePayload(
            descriptor: bark,
            textValues: ["BARK_SERVER": " https://bark.example.com "],
            boolValues: ["BARK_IS_ARCHIVE": true, "BARK_DEEPLINK_ENABLED": true],
            secretStates: ["BARK_DEVICE_KEY": .clear]
        )
        XCTAssertEqual(savePayload["BARK_SERVER"] as? String, "https://bark.example.com")
        XCTAssertEqual(savePayload["CLEAR_SECRET_FIELDS"] as? [String], ["BARK_DEVICE_KEY"])

        let testOverrides = ChannelSaveBuilder.buildTestOverrides(
            descriptor: bark,
            textValues: ["BARK_SERVER": "https://bark.example.com"],
            boolValues: ["BARK_DEEPLINK_ENABLED": true],
            secretStates: ["BARK_DEVICE_KEY": .clear]
        )
        XCTAssertNil(testOverrides["CLEAR_SECRET_FIELDS"])

        let redacted = ChannelSaveBuilder.redactSecrets(
            in: "Error sending secret-token-999 to https://x.test?key=abc",
            secrets: ["secret-token-999"]
        )
        XCTAssertFalse(redacted.contains("secret-token-999"))
        XCTAssertFalse(redacted.contains("key=abc"))
        XCTAssertTrue(redacted.contains("***"))
    }

    func testBackupPreflightSizeEncodingStructureAndServerBinding() {
        let oversized = Data(repeating: 0x61, count: BackupPreflight.maxImportBytes + 1)
        let overRes = BackupPreflight.validate(
            bytes: oversized,
            fileName: "big.json",
            serverID: "srv-a",
            serverName: "A"
        )
        XCTAssertFalse(overRes.ok)
        XCTAssertTrue(overRes.error?.contains("5MB") == true)

        let badUTF8 = Data([0xFF, 0xFE, 0xFD])
        let utf8Res = BackupPreflight.validate(
            bytes: badUTF8,
            fileName: "bad.json",
            serverID: "srv-a",
            serverName: "A"
        )
        XCTAssertFalse(utf8Res.ok)

        let validJSON = """
        {"categories":["云服务"],"config":{"BARK_DEVICE_KEY":"real-key"},"subscriptions":[{"id":"1","reminderRules":[{"id":"r1"},{"id":"r2"}]},{"id":"2"}]}
        """
        let okRes = BackupPreflight.validate(
            bytes: Data(validJSON.utf8),
            fileName: "ok.json",
            serverID: "srv-a",
            serverName: "实例 A"
        )
        XCTAssertTrue(okRes.ok)
        XCTAssertEqual(okRes.subscriptionCount, 2)
        XCTAssertEqual(okRes.ruleCount, 2)
        XCTAssertEqual(okRes.categoryCount, 1)
        XCTAssertTrue(okRes.hasConfig)
        XCTAssertTrue(okRes.hasSecrets)
        XCTAssertTrue(okRes.isValid(for: "srv-a"))
        XCTAssertFalse(okRes.isValid(for: "srv-b"))
    }

    func testScheduleNormalizationAndMidnightDST() {
        let slots = ScheduleNormalization.normalizeSlots(["18:30", "9", "09:00", "23:59", "invalid", "00:05"])
        XCTAssertEqual(slots, ["00:05", "09:00", "18:30", "23:59"])
        XCTAssertEqual(ScheduleNormalization.clampPaymentHistoryLimit(3), 10)
        XCTAssertEqual(ScheduleNormalization.clampPaymentHistoryLimit(5000), 1000)

        let now = DateParsing.parseISO8601("2026-12-28T23:50:00Z")!
        let next = ScheduleNormalization.nextOccurrence(after: now, timezone: "UTC", slots: ["00:05", "09:00"])
        XCTAssertNotNil(next)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        XCTAssertEqual(cal.component(.day, from: next!), 29)
        XCTAssertEqual(cal.component(.hour, from: next!), 0)
        XCTAssertEqual(cal.component(.minute, from: next!), 5)

        // America/New_York spring forward 2026-03-08 02:00 -> 03:00
        let preDST = DateParsing.parseISO8601("2026-03-08T06:30:00Z")! // 01:30 EST
        let afterDST = ScheduleNormalization.nextOccurrence(after: preDST, timezone: "America/New_York", slots: ["03:15"])
        XCTAssertNotNil(afterDST)
    }

    func testAppUpdateSemVerAndIOSOnlyAssetSelection() {
        XCTAssertTrue(AppVersion.parse("v1.2.0") > AppVersion.parse("1.2.0-rc.1"))
        XCTAssertEqual(AppVersion.parse("v1.2.0+45"), AppVersion.parse("1.2.0"))

        let mixedJSON: [String: Any] = [
            "tag_name": "v1.3.0",
            "name": "v1.3.0",
            "body": "Notes",
            "html_url": "https://github.com/Squarelan/SubsTracker-App/releases/tag/v1.3.0",
            "assets": [
                ["name": "SubsTracker-arm64-v8a.apk", "browser_download_url": "https://example.invalid/a.apk", "size": 1000],
                ["name": "SubsTracker-iOS-unsigned.ipa", "browser_download_url": "https://example.invalid/b.ipa", "size": 2000],
                ["name": "SHA256SUMS.txt", "browser_download_url": "https://example.invalid/sum.txt", "size": 100]
            ]
        ]
        let info = AppUpdateInfo.fromGitHubReleaseJSON(mixedJSON, currentVersion: "1.1.0")
        XCTAssertTrue(info.hasUpdate)
        XCTAssertEqual(info.recommendedIOSAsset?.name, "SubsTracker-iOS-unsigned.ipa")

        let apkOnlyJSON: [String: Any] = [
            "tag_name": "v1.3.0",
            "assets": [
                ["name": "SubsTracker-universal.apk", "browser_download_url": "https://example.invalid/a.apk", "size": 1000]
            ]
        ]
        let apkOnly = AppUpdateInfo.fromGitHubReleaseJSON(apkOnlyJSON, currentVersion: "1.1.0")
        XCTAssertNil(apkOnly.recommendedIOSAsset)
    }

    func testNavigationPreferencesLocksCoreTabsAndPersists() {
        let suite = "navprefs.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        var prefs = NavigationPreferences(
            themeMode: .dark,
            palette: .emerald,
            tabs: [
                TabCustomization(id: "subscriptions", title: "订阅", isVisible: false),
                TabCustomization(id: "dashboard", title: "总览", isVisible: false),
                TabCustomization(id: "logs", title: "日志", isVisible: true),
                TabCustomization(id: "settings", title: "设置", isVisible: false)
            ]
        )
        XCTAssertTrue(prefs.isVisible(tabID: "subscriptions"))
        XCTAssertTrue(prefs.isVisible(tabID: "settings"))
        XCTAssertEqual(prefs.hiddenTabIDs, ["dashboard"])
        XCTAssertNotNil(NavigationPreferences.validateTabTitle("一二三四五"))
        XCTAssertNotNil(NavigationPreferences.validateTabTitle("   "))
        XCTAssertNil(NavigationPreferences.validateTabTitle("总览"))

        prefs.saveCurrentAsPreset(name: "夜间精简")
        prefs.save(defaults: defaults, key: "k")
        let loaded = NavigationPreferences.load(defaults: defaults, key: "k")
        XCTAssertEqual(loaded.themeMode, .dark)
        XCTAssertEqual(loaded.palette, .emerald)
        XCTAssertEqual(loaded.presets.first?.name, "夜间精简")
    }

    func testConfigRepositoryRotationTestBackupAndRestore() async throws {
        let creds = InMemoryCredentialStore()
        try creds.saveSession(
            serverID: "srv-a",
            session: AuthSession(token: "old-tok", expiresAt: Date().addingTimeInterval(3600), expiresInSeconds: 3600)
        )
        StubURLProtocol.setHandler { req in
            let url = req.url ?? URL(string: "https://stub.invalid")!
            let path = url.path
            func resp(_ status: Int, _ body: String) -> (HTTPURLResponse, Data) {
                let http = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
                return (http, Data(body.utf8))
            }
            func bodyData(_ request: URLRequest) -> Data {
                if let b = request.httpBody { return b }
                guard let stream = request.httpBodyStream else { return Data() }
                stream.open()
                defer { stream.close() }
                var out = Data()
                let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: 1024)
                defer { buf.deallocate() }
                while stream.hasBytesAvailable {
                    let n = stream.read(buf, maxLength: 1024)
                    if n > 0 { out.append(buf, count: n) } else { break }
                }
                return out
            }
            if path == "/api/config" {
                return resp(200, #"{"success":true,"token":"rotated-tok","expiresInSeconds":7200,"config":{"ADMIN_USERNAME":"admin"}}"#)
            }
            if path == "/api/test-notification" {
                let obj = (try? JSONSerialization.jsonObject(with: bodyData(req)) as? [String: Any]) ?? [:]
                XCTAssertNil(obj["CLEAR_SECRET_FIELDS"])
                return resp(200, #"{"success":true,"message":"已发送"}"#)
            }
            if path == "/api/backup" {
                XCTAssertEqual(url.query, "includeSecrets=0")
                return resp(200, #"{"subscriptions":[]}"#)
            }
            if path == "/api/restore" {
                return resp(200, #"{"success":true,"message":"恢复完成","stats":{"subscriptions":3,"reminderRules":4,"categories":2,"configRestored":true,"secretsApplied":false,"failedItems":["sub-x"]}}"#)
            }
            return resp(404, "{}")
        }
        let client = APIClient(
            serverID: "srv-a",
            baseURL: "https://stub.invalid",
            tokenStore: creds,
            session: StubURLProtocol.makeSession()
        )
        let repo = ConfigRepository(client: client)

        let upd = try await repo.updateConfig(["ADMIN_PASSWORD": "newpassword123"])
        XCTAssertEqual(upd.rotatedSession?.token, "rotated-tok")
        XCTAssertEqual(try creds.readSession(serverID: "srv-a")?.token, "rotated-tok")

        let msg = try await repo.testChannel(type: "bark", overrides: ["CLEAR_SECRET_FIELDS": ["BARK_DEVICE_KEY"]])
        XCTAssertEqual(msg, "已发送")

        let exported = try await repo.exportBackup(includeSecrets: false)
        XCTAssertTrue(exported.contains("subscriptions"))

        let restored = try await repo.importBackup(
            backupJSONData: Data(#"{"subscriptions":[]}"#.utf8),
            mode: "merge",
            includeSecrets: false
        )
        XCTAssertEqual(restored.subscriptions, 3)
        XCTAssertEqual(restored.reminderRules, 4)
        XCTAssertEqual(restored.categories, 2)
        XCTAssertEqual(restored.failedItems, ["sub-x"])
    }
}
