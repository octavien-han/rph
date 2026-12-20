import ActivityKit
import Foundation
import RPHCore

struct RPHActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var count: Int
        var perHour: Double
        var isTracking: Bool
    }

    static func content(for record: TrackingRecord, at now: Date) -> ActivityContent<ContentState> {
        let pace = record.activePace(at: now)
        return ActivityContent(
            state: ContentState(count: pace?.count ?? 0, perHour: pace?.perHour ?? 0, isTracking: pace != nil),
            staleDate: record.activeSession(at: now)?.expiry ?? now.addingTimeInterval(90)
        )
    }

    static func update(_ content: ActivityContent<ContentState>) async {
        for activity in Activity<RPHActivity>.activities { await activity.update(content) }
    }

    static func end() async {
        for activity in Activity<RPHActivity>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
