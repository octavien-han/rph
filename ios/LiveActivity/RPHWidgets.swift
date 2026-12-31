import ActivityKit
import RPHCore
import SwiftUI
import WidgetKit

@main
struct RPHWidgets: WidgetBundle {
    var body: some Widget {
        RPHLiveWidget()
        RPHTodayWidget()
    }
}

private struct RPHLiveWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RPHActivity.self) { context in
            HStack {
                VStack(alignment: .leading) {
                    Text("Reels per hour").font(.headline)
                    Text(context.isStale ? "Last reported · open RPH"
                         : context.state.isTracking ? reelCount(context.state.count) : "Waiting for broadcast")
                        .font(.caption)
                }
                Spacer()
                rate(context)
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { rate(context) }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(reelCount(context.state.count))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.isStale ? "Open RPH to refresh" : "RPH Screen Broadcast").font(.caption)
                }
            } compactLeading: {
                rate(context).font(.caption2)
            } compactTrailing: {
                Text("\(context.state.count)").monospacedDigit()
                    .accessibilityLabel("\(context.state.count) reels")
            } minimal: {
                VStack(spacing: 0) {
                    Text(context.state.perHour, format: .number.grouping(.never).precision(.fractionLength(0)))
                        .font(.caption2.weight(.semibold))
                    Text(context.state.count, format: .number.grouping(.never))
                        .font(.system(size: 8, weight: .medium))
                }
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(context.state.perHour, format: .number.precision(.fractionLength(0))) reels per hour, \(context.state.count) reels this session")
            }
        }
    }

    private func rate(_ context: ActivityViewContext<RPHActivity>) -> some View {
        Text("\(context.state.perHour, format: .number.precision(.fractionLength(0))) RPH")
            .monospacedDigit()
    }

    private func reelCount(_ count: Int) -> LocalizedStringKey {
        count == 1 ? "1 reel" : "\(count) reels"
    }
}

private struct RPHTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: SharedConfiguration.widgetKind, provider: TodayProvider()) { entry in
            VStack(alignment: .leading, spacing: 4) {
                Label("Today", systemImage: "play.rectangle").font(.headline)
                if let pace = entry.pace {
                    Text("\(pace.perHour, format: .number.precision(.fractionLength(0...1))) RPH")
                        .font(.title2.bold().monospacedDigit())
                        .minimumScaleFactor(0.6)
                    Text("\(pace.count) detected").font(.caption)
                } else {
                    Text("Open RPH").font(.caption)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Today’s Reels")
        .description("An occasional snapshot of today’s reel count and pace.")
        .supportedFamilies([.systemSmall])
    }
}

private struct TodayProvider: TimelineProvider {
    struct Entry: TimelineEntry {
        let date: Date
        let pace: Pace?
    }

    func placeholder(in context: Context) -> Entry { entry() }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let snapshot = entry()
        completion(Timeline(entries: [snapshot], policy: .after(snapshot.date.addingTimeInterval(900))))
    }

    private func entry() -> Entry {
        let now = Date()
        let record = try? SharedConfiguration.makeStore().load()
        return Entry(date: now, pace: record.map { PaceSummary(record: $0, now: now).today })
    }
}
