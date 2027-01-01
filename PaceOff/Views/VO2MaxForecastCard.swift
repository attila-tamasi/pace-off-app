// VO2MaxForecastCard.swift
// The VO₂ max screen's "next 8 weeks": the last three months' readings and
// two bands from there, one with three runs a week and one if nothing
// changes (`VO2MaxForecast`). Always bands, and called an estimate.

import SwiftUI
import Charts

struct VO2MaxForecastCard: View {

    let forecast: VO2MaxForecast
    let readings: [VO2MaxSnapshot]

    /// Room above the chart for the "Today" label.
    @ScaledMetric(relativeTo: .caption2) private var todayLabelHeight: CGFloat = 14

    private let runningColor = BrandPalette.goodText
    private let notRunningColor = BrandPalette.stopText

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("THE NEXT 8 WEEKS")
                .font(.system(.caption, design: .rounded, weight: .semibold))
                .kerning(1.2)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Text(forecast.sentence)
                .font(.system(.title3, design: .rounded, weight: .semibold))
            chart.padding(.top, todayLabelHeight)
            if forecast.range != nil {
                Label {
                    Text("Average range for your age")
                } icon: {
                    Image(systemName: "square.fill").foregroundStyle(Color.secondary.opacity(0.35))
                }
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(.secondary)
            }
            row(forecast.runningTitle, forecast.runningEnd, color: runningColor)
            row(forecast.notRunningTitle, forecast.notRunningEnd, color: notRunningColor)
            Text("An estimate, not a promise. It applies average changes from published studies to your last reading, and the loss was measured in trained people. Yours can be larger or smaller. Not medical advice.")
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
    }

    /// The arrow says where the band heads from today, so the colour isn't
    /// alone in telling the two apart.
    private func row(_ title: String, _ band: VO2MaxForecast.Band, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: arrow(band))
                .foregroundStyle(color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(.secondary)
                Text(VO2MaxForecast.text(band))
                    .font(.system(.headline, design: .rounded, weight: .bold))
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func arrow(_ band: VO2MaxForecast.Band) -> String {
        let today = forecast.running[forecast.running.count - 2]
        if band.low > today.high { return "arrow.up.right" }
        return band.high < today.low ? "arrow.down.right" : "arrow.right"
    }

    // MARK: - Chart

    private var recent: [VO2MaxSnapshot] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -90, to: Date()) ?? Date()
        return readings.filter { $0.date >= cutoff }.sorted { $0.date < $1.date }
    }

    private var chart: some View {
        Chart {
            if let range = forecast.range {
                RectangleMark(
                    yStart: .value("Average from", min(max(range.lower, yDomain.lowerBound), yDomain.upperBound)),
                    yEnd: .value("Average to", max(min(range.upper, yDomain.upperBound), yDomain.lowerBound))
                )
                .foregroundStyle(Color.secondary.opacity(0.14))
            }
            // From an older reading to today, the same for both.
            ForEach(forecast.running.dropLast(), id: \.date) { band in
                AreaMark(
                    x: .value("Date", band.date),
                    yStart: .value("From", band.low),
                    yEnd: .value("To", band.high),
                    series: .value("Future", "sinceReading")
                )
                .foregroundStyle(Color.secondary.opacity(0.45))
            }
            ForEach(forecast.notRunning.suffix(2), id: \.date) { band in
                AreaMark(
                    x: .value("Date", band.date),
                    yStart: .value("From", band.low),
                    yEnd: .value("To", band.high),
                    series: .value("Future", "notRunning")
                )
                .foregroundStyle(notRunningColor.opacity(0.45))
            }
            ForEach(forecast.running.suffix(2), id: \.date) { band in
                AreaMark(
                    x: .value("Date", band.date),
                    yStart: .value("From", band.low),
                    yEnd: .value("To", band.high),
                    series: .value("Future", "running")
                )
                .foregroundStyle(runningColor.opacity(0.45))
            }
            RuleMark(x: .value("Today", Date()))
                .foregroundStyle(Color.secondary.opacity(0.6))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .annotation(position: .top, alignment: .center) {
                    Text("Today")
                        .font(.system(.caption2, design: .rounded, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            ForEach(recent, id: \.date) { reading in
                LineMark(
                    x: .value("Date", reading.date),
                    y: .value("VO₂ Max", reading.value)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(BrandPalette.fitness)
            }
        }
        .chartYScale(domain: yDomain)
        .chartYAxis { AxisMarks(position: .leading) }
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month(.abbreviated))
            }
        }
        .frame(height: 220)
        // The sentence above and the two rows below say what it shows.
        .accessibilityHidden(true)
    }

    private var yDomain: ClosedRange<Double> {
        let values = recent.map(\.value) + (forecast.running + forecast.notRunning).flatMap { [$0.low, $0.high] }
        guard let low = values.min(), let high = values.max() else { return 30...60 }
        return (low - 1.5)...(high + 1.5)
    }
}

#if DEBUG
#Preview("Next 8 weeks") {
    let readings = VO2MaxSnapshot.samplesFalling
    ScrollView {
        if let forecast = VO2MaxForecast(readings: readings, runs: RunRecord.samplesEvery(3, from: 28),
                                         trainingBreak: TrainingBreak(days: 28),
                                         range: .average(age: 44, sex: .male), today: Date()) {
            VO2MaxForecastCard(forecast: forecast, readings: readings).padding()
        }
    }
    .background(Color(.systemGroupedBackground))
}
#endif
