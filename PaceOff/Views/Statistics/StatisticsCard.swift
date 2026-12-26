// StatisticsCard.swift
// The cards of the iPad's Statistics screen: a name, one big number, a line
// of detail and room for a chart, on the grouped surface Health uses. The
// text is primary or secondary and only the symbol is tinted, so it stays
// readable at any contrast setting.

import SwiftUI
import Charts

struct StatisticsCard<Content: View>: View {

    let title: LocalizedStringKey
    let systemImage: String
    let tint: Color
    let value: String
    var unit: String? = nil
    var detail: String? = nil
    /// The screen the card's heading opens, when it has one.
    var destination: StatisticsDestination? = nil
    @ViewBuilder var content: () -> Content

    private static var cornerRadius: CGFloat { 20 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let destination {
                NavigationLink(value: destination) {
                    HStack {
                        heading
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right")
                            .font(.system(.footnote, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    // A full-size target without growing the card.
                    .padding(.vertical, 12)
                    .contentShape(.rect)
                    .hoverEffect(.highlight)
                }
                .buttonStyle(.plain)
                .padding(.vertical, -12)
            } else {
                heading
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if let unit {
                    Text(unit)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            if let detail {
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private var heading: some View {
        Label {
            Text(title).foregroundStyle(.primary)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(tint)
        }
        .font(.system(.subheadline, weight: .semibold))
        .accessibilityAddTraits(.isHeader)
    }
}

extension StatisticsCard where Content == EmptyView {
    init(title: LocalizedStringKey, systemImage: String, tint: Color,
         value: String, unit: String? = nil, detail: String? = nil) {
        self.init(title: title, systemImage: systemImage, tint: tint,
                  value: value, unit: unit, detail: detail) { EmptyView() }
    }
}

/// The Health metrics whose cards open their own screen.
enum StatisticsDestination: Hashable {
    case vo2Max, restingHeartRate, hrv
}

/// One metric over the range: a line, a dot per reading while there are few
/// enough to tell apart, and the reading under the finger or pointer in
/// place of the card's detail line.
struct TrendCard: View {

    let title: LocalizedStringKey
    let systemImage: String
    let tint: Color
    let points: [StatisticsPoint]
    let span: ClosedRange<Date>
    let range: StatisticsRange
    let value: String
    let unit: String
    let detail: String
    /// What stands in the chart's place without readings.
    let emptyText: LocalizedStringKey
    /// What one point averages, so a selected one is named for it.
    let step: Calendar.Component
    /// The axis's marks where round decimals wouldn't read as round (pace).
    /// Lower is better there, so the axis is turned over and better is up.
    var ticks: [Double] = []
    var destination: StatisticsDestination? = nil
    /// A reading in words, on the axis and for the selected point.
    let format: (Double) -> String

    @State private var selectedDate: Date?

    private static var chartHeight: CGFloat { 190 }
    /// More dots than this run into each other.
    private static var maxDots: Int { 60 }

    private var selected: StatisticsPoint? {
        guard let selectedDate else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selectedDate)) < abs($1.date.timeIntervalSince(selectedDate)) }
    }

    var body: some View {
        StatisticsCard(title: title, systemImage: systemImage, tint: tint,
                       value: value, unit: points.isEmpty ? nil : unit,
                       detail: points.isEmpty ? nil : selected.map(selectionText) ?? detail,
                       destination: destination) {
            if points.isEmpty {
                Text(emptyText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: Self.chartHeight, alignment: .topLeading)
            } else {
                chart
            }
        }
    }

    private func selectionText(_ point: StatisticsPoint) -> String {
        "\(StatisticsDates.point(point.date, by: step)): \(format(point.value)) \(unit)"
    }

    private var chart: some View {
        Chart {
            ForEach(points) { point in
                LineMark(x: .value("Date", point.date), y: .value("Value", point.value))
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
                    .accessibilityLabel(StatisticsDates.point(point.date, by: step))
                    .accessibilityValue("\(format(point.value)) \(unit)")
                if points.count <= Self.maxDots {
                    PointMark(x: .value("Date", point.date), y: .value("Value", point.value))
                        .foregroundStyle(tint)
                        .symbolSize(22)
                        .accessibilityHidden(true)
                }
            }
            if let selected {
                RuleMark(x: .value("Date", selected.date))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .accessibilityHidden(true)
                PointMark(x: .value("Date", selected.date), y: .value("Value", selected.value))
                    .foregroundStyle(tint)
                    .symbolSize(90)
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: span)
        .modifier(TrendAxis(ticks: ticks, format: format))
        .chartXAxis { StatisticsDates.axis(range, in: span) }
        .chartXSelection(value: $selectedDate)
        .frame(height: Self.chartHeight)
        .padding(.top, 6)
        .accessibilityLabel(Text(title))
    }
}

/// A trend's values axis: the given marks, best (lowest) on top, or the
/// chart's own choice.
private struct TrendAxis: ViewModifier {
    let ticks: [Double]
    let format: (Double) -> String

    func body(content: Content) -> some View {
        if let low = ticks.first, let high = ticks.last {
            content
                .chartYScale(domain: [high, low])
                .chartYAxis { AxisMarks(position: .trailing, values: ticks) { mark($0) } }
        } else {
            content
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { mark($0) }
                }
        }
    }

    @AxisMarkBuilder
    private func mark(_ value: AxisValue) -> some AxisMark {
        AxisGridLine()
        AxisValueLabel {
            if let number = value.as(Double.self) { Text(format(number)) }
        }
    }
}

/// Cards in equal columns. A last row that isn't full stretches over the
/// width, so an odd card leaves no hole, and one card is never left alone
/// under three: four sit two by two.
struct CardGrid<Content: View>: View {
    let columns: Int
    let spacing: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        Group(subviews: content) { cards in
            let perRow = columns > 2 && cards.count % columns == 1 ? columns - 1 : max(columns, 1)
            VStack(spacing: spacing) {
                ForEach(Array(stride(from: 0, to: cards.count, by: perRow)), id: \.self) { first in
                    HStack(alignment: .top, spacing: spacing) {
                        ForEach(cards[first..<min(first + perRow, cards.count)]) { $0 }
                    }
                    // Cards of one row are as tall as its tallest.
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Dates as the statistics name them, by how far back the range goes.
enum StatisticsDates {

    /// A point of a trend: a day, or the week or month it averages.
    static func point(_ date: Date, by step: Calendar.Component) -> String {
        switch step {
        case .month:      return date.formatted(.dateTime.month(.wide).year())
        case .weekOfYear: return String(localized: "Week of \(date.formatted(.dateTime.day().month(.wide)))")
        default:          return date.formatted(.dateTime.day().month(.abbreviated).year())
        }
    }

    /// A bar of the distance chart.
    static func bucket(_ date: Date, in range: StatisticsRange) -> String {
        switch range {
        case .month:       return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        case .threeMonths: return String(localized: "Week of \(date.formatted(.dateTime.day().month(.wide)))")
        case .year, .all:  return date.formatted(.dateTime.month(.wide).year())
        }
    }

    /// The dates under a chart. One too close to the end to fit keeps its
    /// grid line and drops its label, which would be cut off.
    static func axis(_ range: StatisticsRange, in span: ClosedRange<Date>) -> some AxisContent {
        let length = span.upperBound.timeIntervalSince(span.lowerBound)
        let format: Date.FormatStyle
        switch range {
        case .month, .threeMonths: format = .dateTime.day().month(.abbreviated)
        case .year:                format = .dateTime.month(.abbreviated)
        case .all:                 format = .dateTime.month(.abbreviated).year()
        }
        return AxisMarks(values: .automatic(desiredCount: 5)) { mark in
            AxisGridLine()
            if let date = mark.as(Date.self), span.upperBound.timeIntervalSince(date) >= length * 0.12 {
                AxisValueLabel(format: format)
            }
        }
    }
}
