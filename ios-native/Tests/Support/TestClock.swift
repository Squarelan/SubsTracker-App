import Foundation

final class TestClock: @unchecked Sendable {
    var now: Date

    init(_ iso8601: String = "2026-12-28T05:00:00Z") {
        let formatter = ISO8601DateFormatter()
        self.now = formatter.date(from: iso8601) ?? Date(timeIntervalSince1970: 1_798_434_000)
    }

    func advance(seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}
