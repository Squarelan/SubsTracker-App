import Foundation

struct ScheduledStubNotification: Equatable {
    let id: String
    let title: String
    let fireDate: Date
}

final class FakeNotifications: @unchecked Sendable {
    var scheduled: [ScheduledStubNotification] = []
    var cleared = false

    func schedule(_ item: ScheduledStubNotification) {
        scheduled.removeAll { $0.id == item.id }
        scheduled.append(item)
    }

    func clearAll() {
        scheduled.removeAll()
        cleared = true
    }
}
