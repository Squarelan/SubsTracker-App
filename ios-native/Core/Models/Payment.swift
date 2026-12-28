import Foundation

public struct PaymentRecord: Codable, Identifiable, Equatable, Sendable {
    public let id: String
    public let date: String
    public let amount: Double
    public let currency: String
    public let type: String
    public let note: String
    public let periodStart: String?
    public let periodEnd: String?

    public init(
        id: String,
        date: String,
        amount: Double,
        currency: String,
        type: String = "manual",
        note: String = "",
        periodStart: String? = nil,
        periodEnd: String? = nil
    ) {
        self.id = id
        self.date = date
        self.amount = amount
        self.currency = currency.uppercased()
        self.type = type
        self.note = note
        self.periodStart = periodStart
        self.periodEnd = periodEnd
    }

    enum CodingKeys: String, CodingKey {
        case id, date, amount, currency, type, note, periodStart, periodEnd
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? ""
        date = try c.decodeIfPresent(String.self, forKey: .date) ?? ""
        amount = try c.decodeIfPresent(Double.self, forKey: .amount) ?? 0
        currency = (try c.decodeIfPresent(String.self, forKey: .currency) ?? "CNY").uppercased()
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "manual"
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        periodStart = try c.decodeIfPresent(String.self, forKey: .periodStart)
        periodEnd = try c.decodeIfPresent(String.self, forKey: .periodEnd)
    }
}
