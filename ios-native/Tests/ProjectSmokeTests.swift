import XCTest
@testable import SubsTrackerCore
import SubsTrackerShared

final class ProjectSmokeTests: XCTestCase {
    func testNoFlutterFrameworkLoadedInHostApp() {
        let loaded = Bundle.allFrameworks.compactMap { $0.bundleURL.lastPathComponent }
        XCTAssertFalse(loaded.contains("Flutter.framework"), "Native target must not load Flutter.framework")
        XCTAssertFalse(loaded.contains("App.framework"), "Native target must not load Flutter App.framework")
    }

    func testPreviewIdentityDoesNotUseProductionIdentifiers() {
        let identity = AppIdentity.from(bundle: Bundle.main)
        XCTAssertTrue(identity.isPreviewOrDevelopment, "Debug/Preview builds must not use production Bundle ID")
        XCTAssertFalse(identity.usesProductionIdentifiers, "Preview config must isolate bundle, group, URL scheme and BGTask")
        XCTAssertEqual(identity.bundleIdentifier, "dev.sqdevs.substracker.native.preview")
        XCTAssertEqual(identity.appGroupID, "group.dev.sqdevs.substracker.native.preview")
        XCTAssertEqual(identity.urlScheme, "substracker-preview")
    }

    func testContractCatalogFreezes30OperationsAnd17Routes() {
        XCTAssertEqual(ContractCatalog.apiOperations.count, 30)
        XCTAssertEqual(ContractCatalog.routedScreens.count, 17)
    }

    func testWidgetSnapshotRoundTripsAndRedactsForLock() throws {
        let payload = WidgetSnapshotPayload.placeholder
        let raw = try payload.encodeJSON()
        let decoded = WidgetSnapshotPayload.decodeJSON(raw)
        XCTAssertEqual(decoded, payload)

        let redacted = payload.redactedForLock(scheme: "substracker-preview")
        XCTAssertEqual(redacted.isPrivate, true)
        XCTAssertEqual(redacted.monthlyRecurring, 0)
        XCTAssertEqual(redacted.upcomingItems.first?.name, "应用已锁定")
    }

    func testSyntheticFixturesExistAndDecode() throws {
        let bundle = Bundle(for: Self.self)
        let fixturePaths = [
            ("Fixtures/api/auth", "json"),
            ("Fixtures/api/bootstrap_server_a", "json"),
            ("Fixtures/api/bootstrap_server_b", "json"),
            ("Fixtures/api/misc_contracts", "json"),
            ("Fixtures/channels/channels_catalog", "json"),
            ("Fixtures/dates/calendar_cases", "json"),
            ("Fixtures/reminders/scheduler_cases", "json"),
            ("Fixtures/migration/legacy_snapshot", "json")
        ]
        for (subpath, ext) in fixturePaths {
            let parts = subpath.split(separator: "/")
            let name = String(parts.last!)
            let dir = parts.dropLast().joined(separator: "/")
            let url = try XCTUnwrap(
                bundle.url(forResource: name, withExtension: ext, subdirectory: dir),
                "Missing fixture \(subpath).\(ext)"
            )
            let data = try Data(contentsOf: url)
            let obj = try JSONSerialization.jsonObject(with: data)
            XCTAssertTrue(obj is [String: Any], "Fixture \(name) must be a JSON object")
        }
    }
}
