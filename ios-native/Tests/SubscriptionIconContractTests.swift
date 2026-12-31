import CryptoKit
import Foundation
import XCTest
@testable import SubsTrackerCore
@testable import SubsTrackerShared

final class SubscriptionIconContractTests: XCTestCase {
    private func fixtureURL(_ name: String) throws -> URL {
        let bundle = Bundle(for: Self.self)
        if let url = bundle.url(forResource: name, withExtension: "json", subdirectory: "Fixtures") {
            return url
        }
        let fallback = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent("\(name).json")
        if FileManager.default.fileExists(atPath: fallback.path) {
            return fallback
        }
        throw NSError(domain: "FixtureMissing", code: 404, userInfo: [NSLocalizedDescriptionKey: name])
    }

    func testFrozenCatalogSHA256AndCounts() throws {
        let data = try Data(contentsOf: fixtureURL("icon-catalog.v1"))
        let digest = SHA256.hash(data: data).map { String(format: "%02X", $0) }.joined()
        XCTAssertEqual(digest, "BC8979202B78703328C6734A8B595A546DE3360665B76BD1BB2403D5F479ECE6")

        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let colors = try XCTUnwrap(obj["colors"] as? [[String: Any]])
        let symbols = try XCTUnwrap(obj["symbols"] as? [[String: Any]])
        XCTAssertEqual(SubscriptionIconContract.colors.count, 10)
        XCTAssertEqual(SubscriptionIconContract.colors.map(\.id), colors.compactMap { $0["id"] as? String })
        XCTAssertEqual(SubscriptionIconContract.symbols.count, 36)
        XCTAssertEqual(SubscriptionIconContract.symbols.map(\.id), symbols.compactMap { $0["id"] as? String })
    }

    func testAll24ContractVectors() throws {
        let data = try Data(contentsOf: fixtureURL("icon-cases"))
        let cases = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        XCTAssertEqual(cases.count, 24)

        for entry in cases {
            let name = (entry["name"] as? String) ?? "unknown"
            let choice = try XCTUnwrap(entry["choice"], name)
            let expectedValid = (entry["valid"] as? Bool) == true
            let result = SubscriptionIconContract.validateJSONObject(choice)

            switch result {
            case .success(let pref):
                XCTAssertTrue(expectedValid, "Expected invalid for \(name)")
                let fields = (entry["fields"] as? [String]) ?? []
                let expected = try XCTUnwrap(entry["expected"] as? [String: String], name)
                let resolved = SubscriptionIconContract.resolve(fields: fields, choice: pref)
                XCTAssertEqual(resolved.mode, expected["mode"], "mode mismatch for \(name)")
                XCTAssertEqual(resolved.value, expected["value"], "value mismatch for \(name)")
                XCTAssertEqual(resolved.color, expected["color"], "color mismatch for \(name)")
            case .failure(let err):
                XCTAssertFalse(expectedValid, "Expected valid for \(name), got \(err.message)")
            }
        }
    }

    func testLegacyMigrationPreservesColorZeroCharPriorityAndDoesNotOverrideRemote() {
        let zeroColor = LegacySubscriptionIconRecord(symbol: nil, color: 0, character: nil)
        let r0 = LegacySubscriptionIconMigrator.convert(zeroColor)
        XCTAssertEqual(r0?.preference, .auto(color: "blue"))

        let both = LegacySubscriptionIconRecord(symbol: "book.fill", color: 3, character: "云")
        let r1 = LegacySubscriptionIconMigrator.convert(both)
        XCTAssertEqual(r1?.preference, .character("云", color: "pink"))

        let unknownSF = LegacySubscriptionIconRecord(symbol: "custom.unknown.symbol", color: 2, character: nil)
        let r2 = LegacySubscriptionIconMigrator.convert(unknownSF)
        XCTAssertEqual(r2?.preference, .auto(color: "purple"))
        XCTAssertEqual(r2?.unmappedSFSymbol, "custom.unknown.symbol")

        let remoteRev1 = SubscriptionIconState(revision: 1, icon: .symbol("music", color: "green"))
        XCTAssertNil(LegacySubscriptionIconMigrator.convert(both, remoteState: remoteRev1))
    }

    func testWidgetSnapshotMasksCustomCharacterWhenLocked() {
        let sub = Subscription(
            id: "s1",
            name: "Secret",
            expiryDate: "2027-01-05T00:00:00Z",
            amount: 99,
            currency: "CNY",
            iconState: SubscriptionIconState(revision: 2, icon: .character("秘", color: "red"))
        )
        let bootstrap = BootstrapData(
            version: "3.0.0",
            serverTime: "2026-12-31T00:00:00Z",
            timezone: "UTC",
            config: SafeConfig(),
            categories: [],
            subscriptions: [sub]
        )

        let locked = WidgetSnapshotBuilder.build(bootstrap: bootstrap, isLocked: true)
        XCTAssertEqual(locked.upcomingItems.first?.iconMode, "symbol")
        XCTAssertEqual(locked.upcomingItems.first?.iconValue, "lock")
        XCTAssertEqual(locked.upcomingItems.first?.iconColor, "gray")

        let unlocked = WidgetSnapshotBuilder.build(bootstrap: bootstrap, isLocked: false)
        XCTAssertEqual(unlocked.upcomingItems.first?.iconMode, "character")
        XCTAssertEqual(unlocked.upcomingItems.first?.iconValue, "秘")
        XCTAssertEqual(unlocked.upcomingItems.first?.iconColor, "red")
    }
}
