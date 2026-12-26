// PaceOffWidget.swift
// Lock Screen widget — today's target distance + status symbol.
// PRD §9.3.

import WidgetKit
import SwiftUI

struct PaceOffEntry: TimelineEntry {
    let date: Date
    /// What the app last cached, whichever day that was.
    let cache: WidgetCache

    /// The cache as of this entry's moment: empty once it's from an
    /// earlier day.
    var today: WidgetCache { cache.asOf(date) }
    var dot: WidgetCache.Dot { cache.dot(at: date) }
}

struct PaceOffProvider: TimelineProvider {

    func placeholder(in context: Context) -> PaceOffEntry {
        PaceOffEntry(date: Date(), cache: .empty)
    }

    func getSnapshot(in context: Context, completion: @escaping (PaceOffEntry) -> Void) {
        completion(PaceOffEntry(date: Date(), cache: WidgetCache.load(from: AppGroup.sharedDefaults)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PaceOffEntry>) -> Void) {
        // One entry now, one at noon for the red dot and one at midnight,
        // when the cached day goes stale. The app reloads the timeline
        // whenever it writes a new day.
        let cache = WidgetCache.load(from: AppGroup.sharedDefaults)
        let entries = WidgetCache.timelineDates(from: Date()).map { PaceOffEntry(date: $0, cache: cache) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct PaceOffWidget: Widget {
    let kind = "PaceOffWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: PaceOffProvider()) { entry in
            PaceOffWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Today's Target")
        .description("Your push for today, on the Lock Screen.")
        .supportedFamilies([
            .accessoryRectangular,
            .accessoryCircular,
            .accessoryInline,
            .systemSmall,
        ])
    }
}

struct PaceOffWidgetView: View {
    let entry: PaceOffEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline:
            Text(inlineText)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text(distanceShort)
                        .font(.system(.title3, design: .rounded, weight: .bold))
                        .minimumScaleFactor(0.6)
                    if today.distanceText(in: units) != nil {
                        Text(units.unit.symbol)
                            .font(.system(.caption2, design: .rounded))
                    }
                }
            }
        case .accessoryRectangular:
            HStack(spacing: 8) {
                statusMark
                VStack(alignment: .leading, spacing: 2) {
                    Text(distanceLabel)
                        .font(.system(.headline, design: .rounded, weight: .bold))
                    // The plan line beats the voice line when a plan is
                    // active — it's the more actionable of the two.
                    Text(planLine ?? voiceLine)
                        .font(.system(.caption2, design: .rounded))
                        .lineLimit(2)
                }
                Spacer()
            }
        default:
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    statusMark
                    Text("TODAY")
                        .font(.system(.caption2, design: .rounded, weight: .bold))
                        .kerning(0.8)
                        .foregroundStyle(.secondary)
                }
                Text(distanceLabel)
                    .font(.system(.largeTitle, design: .rounded, weight: .bold))
                if let planLine {
                    HStack(spacing: 4) {
                        Image(systemName: today.isPlanDayDone
                              ? "checkmark.circle.fill"
                              : today.isStrengthOnlyDay ? "dumbbell.fill" : "calendar")
                            .font(.system(.caption2, weight: .semibold))
                            .foregroundStyle(today.isPlanDayDone ? Color.green : Color.secondary)
                        Text(planLine)
                            .font(.system(.caption2, design: .rounded, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                Text(voiceLine)
                    .font(.system(.caption, design: .rounded))
                    .lineLimit(planLine == nil ? 3 : 2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Everything the views read goes through here, so nothing cached on an
    /// earlier day reaches the screen.
    private var today: WidgetCache { entry.today }

    private var voiceLine: String {
        today.voiceLine ?? "Open Pace Off."
    }

    /// Today's plan line (`WidgetCache.planLine`). Nil when no plan is
    /// active.
    private var planLine: String? { today.planLine }

    /// The day's distance ("8", "10.8"), "Rest" on a plan rest day, "--"
    /// with nothing for today.
    private var distanceShort: String {
        if let distance = today.distanceText(in: units) { return distance }
        return today.target == nil ? "--" : "Rest"
    }

    /// "8 km", "5 mi", "Rest" or "--".
    private var distanceLabel: String {
        today.distanceText(in: units).map { "\($0) \(units.unit.symbol)" } ?? distanceShort
    }

    /// The runner's unit, read from the App Group as the app saved it.
    private var units: UnitFormatter { .runner }

    private var inlineText: String {
        guard today.target != nil else { return "Open Pace Off" }
        return "Pace Off: \(distanceLabel)"
    }

    /// The day's state as a symbol, since the Lock Screen and tinted Home
    /// Screens draw the widget in one colour.
    private var statusMark: some View {
        Image(systemName: statusSymbol)
            .font(.system(.footnote, weight: .bold))
            .foregroundStyle(statusColor)
            .accessibilityLabel(statusLabel)
    }

    private var statusSymbol: String {
        switch entry.dot {
        case .neutral: return "circle.dashed"
        case .green: return "checkmark.circle.fill"
        case .orange: return "circle"
        case .red: return "exclamationmark.circle.fill"
        }
    }

    private var statusLabel: LocalizedStringKey {
        switch entry.dot {
        case .neutral: return "No target yet"
        case .green: return "Nothing left to do today"
        case .orange: return "Still to do today"
        case .red: return "Still to do, and it's past noon"
        }
    }

    /// Green once today is done or on a planned rest day (never the
    /// after-noon nag on one), orange then red while today's run is still
    /// ahead, grey with no target for today.
    private var statusColor: Color {
        switch entry.dot {
        case .neutral: return Color.secondary
        case .green: return Color.green
        case .orange: return Color.orange
        case .red: return Color.red
        }
    }
}

#if DEBUG
private extension PaceOffEntry {
    static var sampleTarget: RunTarget {
        RunTarget(
            distanceMeters: 7_700,
            tone: .firm,
            daysSinceLastRun: 1,
            vo2MaxSlope: -0.05,
            baselineMeters: 7_200,
            ceilingClamped: false,
            fatigueGuardActive: false,
            computedAt: Date()
        )
    }

    static var samplePending: PaceOffEntry {
        PaceOffEntry(date: Date(), cache: WidgetCache(
            target: sampleTarget,
            voiceLine: "Easy 8K. Keep the pace conversational.",
            planSummary: "8.0 km · 5:25–5:45/km"
        ))
    }

    static var sampleDone: PaceOffEntry {
        PaceOffEntry(date: Date(), cache: WidgetCache(
            target: sampleTarget,
            voiceLine: "Done. Recovery walk later if you can.",
            runCompletedToday: true,
            planSummary: "8.0 km · 5:25–5:45/km",
            planCompletedToday: true
        ))
    }

    static var sampleRestDay: PaceOffEntry {
        PaceOffEntry(date: Date(), cache: WidgetCache(
            target: sampleTarget,
            voiceLine: "Recovery is training too.",
            planSummary: "Rest"
        ))
    }

    static var sampleStrengthDay: PaceOffEntry {
        PaceOffEntry(date: Date(), cache: WidgetCache(
            target: sampleTarget,
            voiceLine: "Recovery is training too.",
            planSummary: "Rest",
            strengthSummary: "Kettlebell · 35 min"
        ))
    }

    /// Yesterday's done day, drawn the next morning.
    static var sampleStale: PaceOffEntry {
        PaceOffEntry(
            date: Date().addingTimeInterval(86_400),
            cache: sampleDone.cache
        )
    }
}

#Preview("Widget — system small", as: .systemSmall) {
    PaceOffWidget()
} timeline: {
    PaceOffEntry.samplePending
    PaceOffEntry.sampleDone
    PaceOffEntry.sampleRestDay
    PaceOffEntry.sampleStrengthDay
    PaceOffEntry.sampleStale
}

#Preview("Widget — accessory rectangular", as: .accessoryRectangular) {
    PaceOffWidget()
} timeline: {
    PaceOffEntry.samplePending
}

#Preview("Widget — accessory circular", as: .accessoryCircular) {
    PaceOffWidget()
} timeline: {
    PaceOffEntry.samplePending
}

#Preview("Widget — accessory inline", as: .accessoryInline) {
    PaceOffWidget()
} timeline: {
    PaceOffEntry.samplePending
}
#endif
