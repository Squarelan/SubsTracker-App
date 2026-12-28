import Foundation
import WidgetKit
import SubsTrackerShared

struct SubsTrackerWidgetEntry: TimelineEntry {
    let date: Date
    let payload: WidgetSnapshotPayload?
    let isPlaceholderPreview: Bool
}

struct SnapshotProvider: TimelineProvider {
    private var appGroupID: String {
        AppIdentity.current.appGroupID
    }

    func placeholder(in context: Context) -> SubsTrackerWidgetEntry {
        SubsTrackerWidgetEntry(date: Date(), payload: .placeholder, isPlaceholderPreview: true)
    }

    func getSnapshot(in context: Context, completion: @escaping (SubsTrackerWidgetEntry) -> Void) {
        let loaded = loadSnapshot()
        if context.isPreview && loaded == nil {
            completion(SubsTrackerWidgetEntry(date: Date(), payload: .placeholder, isPlaceholderPreview: true))
            return
        }
        completion(SubsTrackerWidgetEntry(date: Date(), payload: loaded, isPlaceholderPreview: false))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SubsTrackerWidgetEntry>) -> Void) {
        let payload = loadSnapshot()
        let now = Date()
        let tz = payload.flatMap { TimeZone(identifier: $0.timezone) } ?? .current
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = tz
        let startOfToday = calendar.startOfDay(for: now)

        var entries: [SubsTrackerWidgetEntry] = [
            SubsTrackerWidgetEntry(date: now, payload: payload, isPlaceholderPreview: false)
        ]

        if payload != nil {
            for offset in 1...7 {
                if let nextMidnight = calendar.date(byAdding: .day, value: offset, to: startOfToday) {
                    entries.append(
                        SubsTrackerWidgetEntry(date: nextMidnight, payload: payload, isPlaceholderPreview: false)
                    )
                }
            }
        }

        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func loadSnapshot() -> WidgetSnapshotPayload? {
        guard let defaults = UserDefaults(suiteName: appGroupID),
              let raw = defaults.string(forKey: WidgetSnapshotPayload.storageKey) else {
            return nil
        }
        return WidgetSnapshotPayload.decodeJSON(raw)
    }
}
