import Foundation

public struct MigrationJournal: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public let version: Int
    public let migratedAt: Date?
    public let status: String

    public init(version: Int = currentVersion, migratedAt: Date? = nil, status: String = "pending") {
        self.version = version
        self.migratedAt = migratedAt
        self.status = status
    }
}
