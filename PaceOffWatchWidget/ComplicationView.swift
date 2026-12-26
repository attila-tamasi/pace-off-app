// ComplicationView.swift
// Today's run on the watch face and in the Smart Stack. It says the same in
// a tinted face: symbols and words carry the meaning, never colour.

import SwiftUI
import WidgetKit

struct ComplicationView: View {

    /// Today's day, nil until the iPhone has sent one.
    let day: WatchDay?
    let isDone: Bool
    let family: WidgetFamily

    private var units: UnitFormatter { UnitFormatter(unit: day?.unit ?? UnitFormatter.runner.unit) }
    private var goal: (number: String, unit: String)? { day?.goal(in: units) }
    private var number: String? { goal?.number }
    private var distance: String? { day?.goalText(in: units) }

    var body: some View {
        switch family {
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        case .accessoryCorner: corner
        default: circular
        }
    }

    /// The symbol that stands in where no distance fits or none exists.
    private var symbol: String {
        guard let day else { return "iphone" }
        if isDone { return "checkmark" }
        switch day.kind {
        case .rest: return "moon.zzz.fill"
        case .strength: return "dumbbell.fill"
        case .run, .race: return "figure.run"
        }
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let number, !isDone {
                VStack(spacing: -2) {
                    Text(number)
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        .minimumScaleFactor(0.5)
                        .widgetAccentable()
                    Text(goal?.unit ?? "")
                        .font(.caption2)
                }
                .lineLimit(1)
            } else {
                Image(systemName: symbol)
                    .font(.title2)
                    .widgetAccentable()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var corner: some View {
        Group {
            if let number, !isDone {
                Text(number)
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .minimumScaleFactor(0.5)
            } else {
                Image(systemName: symbol).font(.title2)
            }
        }
        .widgetAccentable()
        .widgetLabel { Text(status) }
        .accessibilityLabel(spoken)
    }

    private var inline: some View {
        Label {
            if let day, let distance {
                Text("\(day.title) \(distance)")
            } else {
                Text(status)
            }
        } icon: {
            Image(systemName: symbol)
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 0) {
            Label(day?.title ?? "Pace Off", systemImage: symbol)
                .font(.headline)
                .widgetAccentable()
            if let day, let distance {
                Text(distance)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                Text(isDone ? String(localized: "Done") : day.paceText(in: units) ?? "")
                    .foregroundStyle(.secondary)
            } else {
                Text(day?.strengthSummary ?? day?.voiceLine ?? String(localized: "Open Pace Off on iPhone"))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var status: String {
        guard let day else { return String(localized: "Open on iPhone") }
        return isDone ? String(localized: "Done") : day.title
    }

    private var spoken: String {
        guard let day else { return String(localized: "Open Pace Off on iPhone") }
        if isDone { return String(localized: "Today's run is done") }
        return [day.title, distance].compactMap { $0 }.joined(separator: ", ")
    }
}
