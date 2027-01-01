// StatisticsView.swift
// The iPad's first screen: how much, how fast and how fit, over a range the
// runner picks. The range's totals come first, next to the stretch before
// it, then distance, pace and effort, and fitness. The number of columns
// follows the window's width, down to one.

import SwiftUI
import Charts

struct StatisticsView: View {

    @Environment(StatisticsStore.self) private var store
    @Environment(ProfileStore.self) private var profileStore
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Kilometres or miles, read here so a change in Profile redraws.
    @AppStorage(AppGroup.Keys.distanceUnit, store: AppGroup.sharedDefaults)
    private var distanceUnit: DistanceUnit = .default(for: .current)

    @State private var bestEfforts = BestEffortService.shared
    @State private var profilePresented = false
    @State private var width: CGFloat = 0
    @State private var selectedDate: Date?

    private var units: UnitFormatter { UnitFormatter(unit: distanceUnit) }

    private static let spacing: CGFloat = 12
    private static let margin: CGFloat = 20

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Statistics")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { profilePresented = true } label: {
                            ProfileAvatar(photo: profileStore.photo, name: profileStore.profile?.displayName)
                        }
                        .accessibilityLabel("Profile")
                    }
                }
                .navigationDestination(for: StatisticsDestination.self) { destination in
                    switch destination {
                    case .vo2Max:           VO2MaxDetailView()
                    case .restingHeartRate: HeartTrendDetailView(metric: .restingHeartRate)
                    case .hrv:              HeartTrendDetailView(metric: .hrv)
                    }
                }
        }
        .sheet(isPresented: $profilePresented) {
            NavigationStack {
                ProfileView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { profilePresented = false }
                        }
                    }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let report = store.report, !store.runs.isEmpty {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    rangePicker
                    totals(report.runs)
                    MetricSectionHeader(title: "Distance")
                    distanceCards(report)
                    MetricSectionHeader(title: "Pace and effort")
                    effortCards(report)
                    MetricSectionHeader(title: "Fitness and recovery")
                    fitnessCards(report)
                }
                .padding(.horizontal, Self.margin)
                .padding(.bottom, 32)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            }
            .background(Color(.systemGroupedBackground))
            .refreshable { await store.refresh() }
        } else if store.hasLoaded {
            NoRunsView()
        } else {
            ProgressView("Reading your runs…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Layout

    /// As many equal columns as fit at `minimum` points each, up to `limit`.
    /// Large accessibility text needs about twice the room.
    private func columns(minimum: CGFloat, limit: Int) -> Int {
        let needed = typeSize.isAccessibilitySize ? minimum * 1.8 : minimum
        let available = width - 2 * Self.margin + Self.spacing
        return min(limit, max(1, Int(available / (needed + Self.spacing))))
    }

    private var chartColumns: Int { columns(minimum: 330, limit: 3) }

    // MARK: - Range

    private var rangePicker: some View {
        @Bindable var store = store
        return VStack(alignment: .leading, spacing: 8) {
            Picker("Range", selection: $store.range) {
                Text("30 Days").tag(StatisticsRange.month)
                Text("3 Months").tag(StatisticsRange.threeMonths)
                Text("Year").tag(StatisticsRange.year)
                Text("All").tag(StatisticsRange.all)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 480)
            Text(rangeText)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    /// The days the range covers, and what its totals are measured against.
    private var rangeText: String {
        guard let report = store.report else { return "" }
        let days = (report.runs.start..<report.today).formatted(date: .abbreviated, time: .omitted)
        guard report.runs.previous != nil else { return days }
        switch report.runs.range {
        case .month:       return String(localized: "\(days), compared with the 30 days before")
        case .threeMonths: return String(localized: "\(days), compared with the 13 weeks before")
        case .year:        return String(localized: "\(days), compared with the same days a year earlier")
        case .all:         return days
        }
    }

    // MARK: - Totals

    private func totals(_ statistics: RunStatistics) -> some View {
        let now = statistics.totals, before = statistics.previous
        return CardGrid(columns: columns(minimum: 150, limit: 4), spacing: Self.spacing) {
            StatisticsCard(title: "Distance", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                           tint: BrandPalette.track, value: units.numberOneDecimal(now.meters), unit: units.unit.symbol,
                           detail: change(from: before?.meters, to: now.meters))
            StatisticsCard(title: "Time", systemImage: "stopwatch", tint: BrandPalette.track,
                           value: Self.hours(now.seconds), detail: change(from: before?.seconds, to: now.seconds))
            StatisticsCard(title: "Runs", systemImage: "figure.run", tint: BrandPalette.track,
                           value: now.runCount.formatted(),
                           detail: change(from: before.map { Double($0.runCount) }, to: Double(now.runCount)))
            StatisticsCard(title: "Average pace", systemImage: "speedometer", tint: .teal,
                           value: now.secondsPerKm.map(units.paceNumber(secondsPerKm:)) ?? "--",
                           unit: now.secondsPerKm == nil ? nil : "/\(units.unit.symbol)",
                           detail: paceChange(from: before?.secondsPerKm, to: now.secondsPerKm))
        }
    }

    /// "12% more", "8% less", "No change"; nil without a stretch to
    /// compare with. More isn't always better in running, so it stays
    /// neutral: words, no colour.
    private func change(from before: Double?, to now: Double) -> String? {
        guard let before else { return nil }
        guard let share = RunStatistics.change(from: before, to: now) else {
            return now > 0 ? String(localized: "None before") : String(localized: "No change")
        }
        let percent = Int((abs(share) * 100).rounded())
        if percent == 0 { return String(localized: "No change") }
        return share > 0 ? String(localized: "\(percent)% more") : String(localized: "\(percent)% less")
    }

    private func paceChange(from before: Double?, to now: Double?) -> String? {
        guard let before, let now else { return nil }
        let seconds = Int((units.secondsPerUnit(secondsPerKm: now) - units.secondsPerUnit(secondsPerKm: before)).rounded())
        if seconds == 0 { return String(localized: "No change") }
        return seconds < 0 ? String(localized: "\(-seconds) s faster") : String(localized: "\(seconds) s slower")
    }

    /// "42 h 05 min", "35 min".
    private static func hours(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        guard minutes >= 60 else { return String(localized: "\(minutes) min") }
        return String(localized: "\(minutes / 60) h \(String(format: "%02d", minutes % 60)) min")
    }

    // MARK: - Distance

    private func distanceCards(_ report: StatisticsReport) -> some View {
        CardGrid(columns: columns(minimum: 330, limit: 2), spacing: Self.spacing) {
            distanceCard(report.runs)
            yearsCard(report.runs.years, today: report.today)
        }
    }

    private func distanceCard(_ statistics: RunStatistics) -> some View {
        let range = statistics.range
        let selected = selectedDate.flatMap { date in statistics.buckets.last { $0.start <= date } }
        let title: LocalizedStringKey
        switch range {
        case .month:       title = "Per day"
        case .threeMonths: title = "Per week"
        case .year, .all:  title = "Per month"
        }
        let shown = selected?.meters ?? statistics.totals.meters / Double(max(statistics.buckets.count, 1))
        let detail = selected.map { bucket in
            "\(StatisticsDates.bucket(bucket.start, in: range)) · \(Self.runCount(bucket.runCount))"
        } ?? String(localized: "On average. Longest run \(units.distanceOneDecimal(statistics.totals.longestMeters))")
        let first = statistics.buckets.first?.start ?? statistics.start
        let last = statistics.buckets.last?.start ?? first
        let end = Calendar.current.date(byAdding: range.bucket, value: 1, to: last) ?? last
        return StatisticsCard(title: title, systemImage: "chart.bar.fill", tint: BrandPalette.track,
                              value: units.numberOneDecimal(shown), unit: units.unit.symbol, detail: detail) {
            Chart(statistics.buckets) { bucket in
                BarMark(x: .value("Date", bucket.start, unit: range.bucket),
                        y: .value("Distance", units.value(bucket.meters)))
                    .foregroundStyle(BrandPalette.trackFill)
                    .opacity(selected == nil || selected == bucket ? 1 : 0.35)
                    .cornerRadius(CornerRadius.bar)
                    .accessibilityLabel(StatisticsDates.bucket(bucket.start, in: range))
                    .accessibilityValue("\(units.distanceOneDecimal(bucket.meters)), \(Self.runCount(bucket.runCount))")
            }
            .chartXAxis { StatisticsDates.axis(range, in: first...max(first, end)) }
            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) }
            .chartXSelection(value: $selectedDate)
            .frame(height: 230)
            .padding(.top, 6)
            .accessibilityLabel(Text(title))
        }
    }

    private static func runCount(_ count: Int) -> String {
        count == 1 ? String(localized: "1 run") : String(localized: "\(count) runs")
    }

    private func yearsCard(_ years: RunStatistics.YearComparison, today: Date) -> some View {
        let cal = Calendar.current
        let thisYear = today.formatted(.dateTime.year())
        let lastYear = (cal.date(byAdding: .year, value: -1, to: today) ?? today).formatted(.dateTime.year())
        let detail: String
        if let before = years.metersLastYearToDate {
            let gap = years.metersThisYear - before
            let distance = units.distanceOneDecimal(abs(gap))
            detail = gap >= 0
                ? String(localized: "\(distance) more than \(lastYear) to this day")
                : String(localized: "\(distance) less than \(lastYear) to this day")
        } else {
            detail = String(localized: "Since 1 January")
        }
        let first = years.thisYear.first?.date ?? today
        let end = max(first, years.thisYear.last?.date ?? first, years.lastYear.last?.date ?? first)
        return StatisticsCard(title: "This year", systemImage: "calendar", tint: BrandPalette.track,
                              value: units.numberOneDecimal(years.metersThisYear), unit: units.unit.symbol,
                              detail: detail) {
            Chart {
                ForEach(years.lastYear) { point in
                    LineMark(x: .value("Date", point.date), y: .value("Distance", units.value(point.value)),
                             series: .value("Year", lastYear))
                        .foregroundStyle(by: .value("Year", lastYear))
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 5]))
                }
                ForEach(years.thisYear) { point in
                    LineMark(x: .value("Date", point.date), y: .value("Distance", units.value(point.value)),
                             series: .value("Year", thisYear))
                        .foregroundStyle(by: .value("Year", thisYear))
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round))
                }
            }
            .chartForegroundStyleScale(domain: [thisYear, lastYear], range: [BrandPalette.track, Color.secondary])
            .chartLegend(years.lastYear.isEmpty ? .hidden : .visible)
            .chartXAxis { StatisticsDates.axis(.year, in: first...end) }
            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) }
            .frame(height: 230)
            .padding(.top, 6)
            .accessibilityLabel(Text("This year"))
        }
    }

    // MARK: - Pace and effort

    private func effortCards(_ report: StatisticsReport) -> some View {
        let statistics = report.runs
        let each = statistics.range.bucket == .month
            ? String(localized: "Average of each month's runs")
            : String(localized: "Average of each run")
        // In seconds per the runner's unit, so the axis is round in it.
        let pace = statistics.pace.map {
            StatisticsPoint(date: $0.date, value: units.secondsPerUnit(secondsPerKm: $0.value))
        }
        return CardGrid(columns: chartColumns, spacing: Self.spacing) {
            TrendCard(title: "Pace", systemImage: "speedometer", tint: .teal,
                      points: pace, span: span(report), range: statistics.range,
                      value: statistics.totals.secondsPerKm.map(units.paceNumber(secondsPerKm:)) ?? "--",
                      unit: "/\(units.unit.symbol)", detail: each,
                      emptyText: "No runs with a pace in this range.", step: statistics.range.runStep,
                      ticks: RunStatistics.paceTicks(pace.map(\.value)), format: Self.clock)
            TrendCard(title: "Heart rate on runs", systemImage: "heart.fill", tint: .pink,
                      points: statistics.heartRate, span: span(report), range: statistics.range,
                      value: Self.mean(statistics.heartRate), unit: "bpm", detail: each,
                      emptyText: "No runs with heart rate in this range.", step: statistics.range.runStep, format: Self.whole)
            TrendCard(title: "Cadence", systemImage: "metronome", tint: .indigo,
                      points: statistics.cadence, span: span(report), range: statistics.range,
                      value: Self.mean(statistics.cadence), unit: "spm", detail: each,
                      emptyText: "No runs with steps in this range.", step: statistics.range.runStep, format: Self.whole)
            if !bestEfforts.log.bests.isEmpty { bestEffortsCard }
        }
    }

    private var bestEffortsCard: some View {
        let bests = bestEfforts.log.bests
        return StatisticsCard(title: "Best efforts", systemImage: "trophy.fill", tint: BrandPalette.track,
                              value: bests.first.map { BestEffortLog.formatTime($0.seconds) } ?? "--",
                              unit: bests.first?.distance.displayName,
                              detail: String(localized: "Your fastest stretches inside longer runs, whatever the range")) {
            VStack(spacing: 0) {
                ForEach(bests.dropFirst(), id: \.distance) { effort in
                    Divider()
                    LabeledContent {
                        Text(BestEffortLog.formatTime(effort.seconds))
                            .font(.system(.body, design: .rounded, weight: .semibold))
                            .foregroundStyle(.primary)
                            .monospacedDigit()
                    } label: {
                        Text(effort.distance.displayName)
                        Text(effort.runStart.formatted(.dateTime.day().month(.abbreviated).year()))
                    }
                    .padding(.vertical, 8)
                }
            }
            .padding(.top, 6)
        }
    }

    // MARK: - Fitness and recovery

    private func fitnessCards(_ report: StatisticsReport) -> some View {
        let range = report.runs.range
        let latest = String(localized: "Latest")
        return CardGrid(columns: chartColumns, spacing: Self.spacing) {
            TrendCard(title: "VO₂ max", systemImage: "lungs.fill", tint: BrandPalette.fitness,
                      points: report.vo2Max, span: span(report), range: range,
                      value: report.vo2Max.last.map { Self.oneDecimal($0.value) } ?? "--",
                      unit: "ml/kg/min", detail: latest,
                      emptyText: "No VO₂ max in this range. Apple Watch records one on outdoor runs and walks.",
                      step: range.readingStep,
                      destination: .vo2Max, format: Self.oneDecimal)
            TrendCard(title: "Resting heart rate", systemImage: "heart.fill", tint: .pink,
                      points: report.restingHeartRate, span: span(report), range: range,
                      value: report.restingHeartRate.last.map { Self.whole($0.value) } ?? "--",
                      unit: "bpm", detail: latest, emptyText: "No resting heart rate in this range.",
                      step: range.readingStep,
                      destination: .restingHeartRate, format: Self.whole)
            TrendCard(title: "Heart rate variability", systemImage: "waveform.path.ecg", tint: .pink,
                      points: report.hrv, span: span(report), range: range,
                      value: report.hrv.last.map { Self.whole($0.value) } ?? "--",
                      unit: "ms", detail: latest, emptyText: "No HRV in this range.",
                      step: range.readingStep,
                      destination: .hrv, format: Self.whole)
        }
    }

    // MARK: - Helpers

    /// Every trend shares the range's own dates, so they line up.
    private func span(_ report: StatisticsReport) -> ClosedRange<Date> {
        min(report.runs.start, report.today)...report.today
    }

    /// "5:32", cut to the second as every pace in the app is; the sliver
    /// keeps 480 from reading 7:59 after a unit conversion.
    private static func clock(_ seconds: Double) -> String {
        let whole = Int(seconds + 0.001)
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    private static func whole(_ value: Double) -> String { Int(value.rounded()).formatted() }

    private static func oneDecimal(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }

    private static func mean(_ points: [StatisticsPoint]) -> String {
        guard !points.isEmpty else { return "--" }
        return whole(points.map(\.value).reduce(0, +) / Double(points.count))
    }
}

/// Health read, no run in it. HealthKit never says whether access was
/// refused, and a new iPad may still be waiting for iCloud, so it names
/// both.
struct NoRunsView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        ContentUnavailableView {
            Label("No runs on this iPad yet", systemImage: "figure.run")
        } description: {
            Text("Your runs arrive from your iPhone through iCloud. Turn on Health in Settings, under your name and iCloud, on both devices. Then check that Runlark may read your workouts in the Health app.")
        } actions: {
            Button("Open Health") {
                if let url = URL(string: "x-apple-health://") { openURL(url) }
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
        }
        .frame(maxWidth: 480)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
    }
}

#if DEBUG
#Preview("Statistics") {
    StatisticsView()
        .environment(StatisticsStore.preview)
        .environment(PreviewProfileStore.populated)
}

#Preview("No runs") {
    NoRunsView()
}
#endif
