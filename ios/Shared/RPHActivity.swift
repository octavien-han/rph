import ActivityKit
import Foundation
import OSLog
import RPHCore

struct RPHActivity: ActivityAttributes {
    static let log = Logger(subsystem: "app.rph", category: "LiveActivity")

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

    static func update(_ content: ActivityContent<ContentState>, observedAt: Date) async {
        let activities = Activity<RPHActivity>.activities
        if activities.isEmpty {
            log.info("ActivityKit found no activities; count=\(content.state.count, privacy: .public)")
        }
        for activity in activities {
            guard !Task.isCancelled else { return }
            log.info("ActivityKit update started; count=\(content.state.count, privacy: .public), state=\(String(describing: activity.activityState), privacy: .public)")
            if #available(iOS 17.2, *) {
                await activity.update(content, timestamp: observedAt)
            } else {
                await activity.update(content)
            }
            log.info("ActivityKit update returned; count=\(content.state.count, privacy: .public)")
        }
    }

    static func end() async {
        for activity in Activity<RPHActivity>.activities {
            guard !Task.isCancelled else { return }
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
}
