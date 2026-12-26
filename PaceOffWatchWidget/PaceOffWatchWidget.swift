// PaceOffWatchWidget.swift
// The watch face complications and Smart Stack widget. They read what
// `WatchDayReceiver` keeps in this watch's App Group, and it reloads them
// whenever the phone sends a new day or a run ends.

import SwiftUI
import WidgetKit

struct WatchDayEntry: TimelineEntry {
    let date: Date
    /// The day at this entry's moment: nil once it's from an earlier date.
    let day: WatchDay?
    let isDone: Bool
    /// Lifts the widget in the Smart Stack while today's run is ahead.
    let relevance: TimelineEntryRelevance?

    init(date: Date, stored: WatchDay?, lastRun: RunRecord?) {
        self.date = date
        day = stored?.asOf(date)
        isDone = day?.isDone(lastWatchRun: lastRun) ?? false
        relevance = TimelineEntryRelevance(score: day?.isRunDay == true && !isDone ? 50 : 1)
    }
}

struct WatchDayProvider: TimelineProvider {

    private func entry(at date: Date) -> WatchDayEntry {
        WatchDayEntry(date: date, stored: WatchDay.load(from: AppGroup.sharedDefaults),
                      lastRun: WatchDay.loadLastRun(from: AppGroup.sharedDefaults))
    }

    /// The day the gallery shows before the phone has sent one.
    private static func sample(at date: Date) -> WatchDayEntry {
        WatchDayEntry(date: date,
                      stored: WatchDay(computedAt: date, kind: .run, title: WorkoutKind.easy.displayName,
                                       distanceMeters: UnitFormatter.runner.unit.meters * 8,
                                       unit: UnitFormatter.runner.unit),
                      lastRun: nil)
    }

    func placeholder(in context: Context) -> WatchDayEntry { Self.sample(at: Date()) }

    func getSnapshot(in context: Context, completion: @escaping (WatchDayEntry) -> Void) {
        let now = entry(at: Date())
        completion(context.isPreview && now.day == nil ? Self.sample(at: Date()) : now)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchDayEntry>) -> Void) {
        // Now, and midnight, when the day goes stale.
        let now = Date()
        let midnight = Calendar.current.dateInterval(of: .day, for: now)?.end
        completion(Timeline(entries: [now, midnight].compactMap { $0 }.map(entry), policy: .atEnd))
    }
}

private struct WatchDayEntryView: View {
    let entry: WatchDayEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        ComplicationView(day: entry.day, isDone: entry.isDone, family: family)
    }
}

@main
struct PaceOffWatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PaceOffWatchWidget", provider: WatchDayProvider()) { entry in
            WatchDayEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Today's Run")
        .description("Today's distance, on your watch face.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryCorner, .accessoryInline])
    }
}
