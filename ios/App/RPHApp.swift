import ActivityKit
import ReplayKit
import RPHCore
import SwiftUI

@main
struct RPHApp: App {
    var body: some Scene {
        WindowGroup { Dashboard() }
    }
}

@MainActor
private final class DashboardModel: ObservableObject {
    @Published private(set) var record = TrackingRecord()
    @Published private(set) var storageError: String?
    @Published private(set) var liveMessage: String?

    private let store = SharedConfiguration.makeStore()

    func refresh() async {
        do {
            record = try store.load()
            storageError = nil
        } catch {
            storageError = error.localizedDescription
            return
        }
        let now = Date()
        if record.activeSession(at: now) != nil {
            liveMessage = nil
            let content = RPHActivity.content(for: record, at: now)
            if Activity<RPHActivity>.activities.isEmpty {
                guard UIApplication.shared.applicationState == .active else { return }
                prepareActivity(at: now)
            } else {
                await RPHActivity.update(content, observedAt: now)
            }
        } else if let activity = Activity<RPHActivity>.activities.first,
                  activity.content.state.isTracking || activity.content.staleDate.map({ now >= $0 }) == true {
            await RPHActivity.end()
        }
    }

    func prepareActivity(at now: Date = Date()) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            liveMessage = "Live Activities are disabled in Settings."
            return
        }
        do {
            if Activity<RPHActivity>.activities.isEmpty {
                _ = try Activity.request(
                    attributes: RPHActivity(), content: RPHActivity.content(for: record, at: now), pushType: nil
                )
                RPHActivity.log.info("Host requested a Live Activity")
            }
            liveMessage = record.activeSession(at: now) == nil ? "Ready. Start Screen Broadcast within 90 seconds." : nil
        } catch {
            RPHActivity.log.error("Host could not request a Live Activity: \(error.localizedDescription, privacy: .public)")
            liveMessage = "Couldn’t start a Live Activity. Open RPH and try again."
        }
    }
}

private enum TrackingEvents {
    static let changed = Notification.Name("rphTrackingChanged")

    static let startListening: Void = {
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
                NotificationCenter.default.post(name: changed, object: nil)
            }, SharedConfiguration.changeNotification as CFString, nil, .coalesce
        )
    }()
}

private struct Dashboard: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var model = DashboardModel()

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 5)) { context in
                let summary = PaceSummary(record: model.record, now: max(context.date, .now))
                List {
                    Section("Current pace") {
                        paceRow("Active session", pace: summary.activeSession)
                        paceRow("Last 10 minutes", pace: summary.rolling)
                    }
                    Section("Tracked time") {
                        paceRow("Today", pace: summary.today)
                        paceRow("This week", pace: summary.week)
                    }
                    Section("7-day history") {
                        ForEach(summary.history) { day in
                            paceRow(day.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()), pace: day.pace)
                        }
                    }
                    Section {
                        HStack {
                            Text(summary.activeSession == nil ? "Start Screen Broadcast" : "Screen Broadcast active")
                            Spacer()
                            BroadcastPicker()
                                .frame(width: 48, height: 44)
                                .accessibilityLabel("Screen Broadcast")
                        }
                        Button("Prepare Live Activity") { model.prepareActivity() }
                        if let message = model.liveMessage { Text(message).font(.footnote) }
                        if let error = model.storageError { Text(error).foregroundStyle(.red) }
                    } footer: {
                        Text("Open Instagram Reels after starting. RPH estimates reel changes on the entire screen while broadcasting. Stop when you leave Reels.")
                    }
                    Section("Recent detections") {
                        let detections = model.record.recentDetections()
                        if detections.isEmpty {
                            Text("No detections in the latest broadcast.").foregroundStyle(.secondary)
                        }
                        ForEach(detections) { detection in
                            LabeledContent {
                                if let gap = detection.gap {
                                    Text("\(gap, format: .number.precision(.fractionLength(0...1))) s since previous")
                                } else {
                                    Text("First in session")
                                }
                            } label: {
                                Text(detection.timestamp, format: .dateTime.month(.abbreviated).day().hour().minute().second())
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                .navigationTitle("Reels per hour")
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            _ = TrackingEvents.startListening
            await model.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: TrackingEvents.changed).receive(on: DispatchQueue.main)) { _ in
            Task { await model.refresh() }
        }
    }

    private func paceRow(_ title: String, pace: Pace?) -> some View {
        LabeledContent(title) {
            if let pace {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(pace.perHour, format: .number.precision(.fractionLength(0...1))) RPH")
                        .font(.headline.monospacedDigit())
                    Text("\(pace.count) detected").font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("Not broadcasting").foregroundStyle(.secondary)
            }
        }
    }
}

private struct BroadcastPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView()
        picker.preferredExtension = Bundle.main.bundleIdentifier.map { $0 + SharedConfiguration.broadcastSuffix }
        picker.showsMicrophoneButton = false
        return picker
    }

    func updateUIView(_ picker: RPSystemBroadcastPickerView, context: Context) {}
}
