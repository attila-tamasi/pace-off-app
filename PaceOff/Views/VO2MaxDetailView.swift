// VO2MaxDetailView.swift
// What the runner's VO₂ max means and what to do about it, opened from the
// VO₂ max cards on Today and Trends: where it stands against the average
// range for their age and sex, a warning when it's falling, where it's
// heading in eight weeks, how to raise it, and the last 12 months with the
// range behind them.

import SwiftUI
import Charts

struct VO2MaxDetailView: View {

    /// Absent on screens without the iPhone's tabs.
    @Environment(AppNavigation.self) private var navigation: AppNavigation?
    @Environment(TodayViewModel.self) private var todayVM: TodayViewModel?

    @State private var snapshots: [VO2MaxSnapshot] = []
    @State private var runs: [RunRecord] = []
    @State private var trainingBreak: TrainingBreak?
    @State private var isLoading = true
    /// The engine's reading of the last 4 weeks, worked out when the
    /// readings arrive rather than on every render.
    @State private var trend: PushTargetEngine.VO2Trend?
    @State private var drop: VO2MaxDrop?
    @State private var userAge: Int?
    @State private var healthSex: ReferenceSex?
    @State private var pickedSex = ReferenceSex.saved(in: AppGroup.sharedDefaults)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                summaryHeader
                if isFalling { fallingCard }
                if !snapshots.isEmpty { standingCard }
                if !isLoading, let forecast { VO2MaxForecastCard(forecast: forecast, readings: snapshots) }
                if !isLoading { stepsCard }
                chartCard
                explanationCard
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 40)
            .readableColumn()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("VO₂ Max")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    // MARK: - Header

    private var summaryHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(latestValueText)
                    .scaledFont(size: 64, weight: .bold, design: .rounded)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())
                Text("ml/kg/min")
                    .font(.system(.body, design: .rounded, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            if let standing {
                Label(standing.position.displayName, systemImage: symbol(standing.position))
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .foregroundStyle(color(standing.position))
            }
            if let trend = trendLabel {
                Label(trend.text, systemImage: trend.icon)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                    .foregroundStyle(trend.color)
            }
            if let staleNote {
                Text(staleNote)
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Falling

    private var isFalling: Bool {
        if drop != nil { return true }
        if case .declining? = trend { return true }
        return false
    }

    private var fallingCard: some View {
        card {
            Label("This is going the wrong way", systemImage: "arrow.down.right")
                .font(.system(.headline, design: .rounded, weight: .bold))
                .foregroundStyle(BrandPalette.stopText)
            if let drop {
                Text(drop.sentence)
                    .font(.system(.title3, design: .rounded, weight: .semibold))
            }
            Text("A falling VO₂ max means your heart and muscles use less oxygen. The same pace gets harder, hills and stairs too. It's fitness you had, and it comes back with regular running.")
                .font(.system(.body, design: .rounded))
            if let trainingBreak {
                Text("\(trainingBreak.headline).")
                    .font(.system(.body, design: .rounded, weight: .semibold))
            }
        }
    }

    // MARK: - Where you stand

    private var sex: ReferenceSex? { healthSex ?? pickedSex }

    private var standing: VO2MaxStanding? {
        VO2MaxStanding(value: snapshots.last?.value, age: userAge, sex: sex)
    }

    private var forecast: VO2MaxForecast? {
        VO2MaxForecast(readings: snapshots, runs: runs, trainingBreak: trainingBreak,
                       range: standing?.range, today: Date())
    }

    private var standingCard: some View {
        card {
            heading("WHERE YOU STAND")
            if let standing {
                RangeBar(standing: standing, tint: color(standing.position))
                Text(standingSentence(standing))
                    .font(.system(.body, design: .rounded, weight: .medium))
                Text("Average is the middle half of people your age and sex, measured in US labs (FRIEND registry, 2015). Apple Watch estimates your number, and the Health app may group it differently. Not medical advice.")
                    .font(.system(.footnote, design: .rounded))
                    .foregroundStyle(.secondary)
            } else if userAge == nil {
                Text("Add your date of birth in the Health app to see the average range for your age.")
                    .font(.system(.body, design: .rounded))
            } else if let userAge, !(20...79).contains(userAge) {
                Text("There's no reference range for your age: the data covers ages 20 to 79. Your own trend is what counts.")
                    .font(.system(.body, design: .rounded))
            } else {
                Text("The average range depends on sex, and Health has none set. Whom should Runlark compare you with?")
                    .font(.system(.body, design: .rounded))
            }
            if healthSex == nil, let userAge, (20...79).contains(userAge) {
                Picker("Compare with", selection: $pickedSex) {
                    if pickedSex == nil { Text("Choose").tag(ReferenceSex?.none) }
                    Text("Women").tag(ReferenceSex?.some(.female))
                    Text("Men").tag(ReferenceSex?.some(.male))
                }
                .pickerStyle(.segmented)
                .onChange(of: pickedSex) { _, picked in
                    picked?.save(in: AppGroup.sharedDefaults)
                    todayVM?.updateVO2Standing(sex: healthSex)
                }
            }
        }
    }

    private func standingSentence(_ standing: VO2MaxStanding) -> String {
        let points = number(standing.pointsToNext ?? 0)
        switch standing.position {
        case .below:
            return String(localized: "You're \(points) below the average range for your age. That gap can be closed.")
        case .average:
            return String(localized: "You're in the average range for your age. \(points) more and you're above it.")
        case .above:
            return String(localized: "You're above the average range for your age. Keep running to stay there.")
        }
    }

    private func symbol(_ position: VO2MaxStanding.Position) -> String {
        switch position {
        case .below: "exclamationmark.triangle.fill"
        case .average: "equal.circle.fill"
        case .above: "checkmark.seal.fill"
        }
    }

    private func color(_ position: VO2MaxStanding.Position) -> Color {
        switch position {
        case .below: BrandPalette.stopText
        case .average: BrandPalette.fitness
        case .above: BrandPalette.goodText
        }
    }

    // MARK: - How to raise it

    private var hasPlan: Bool { TrainingPlanStore.shared.activePlan != nil }

    private var stepsCard: some View {
        let steps = VO2MaxStep.steps(position: standing?.position,
                                     runsPerWeek: VO2MaxStep.runsPerWeek(runs, today: Date()),
                                     trainingBreak: trainingBreak, hasPlan: hasPlan)
        return card {
            if standing?.position == .above {
                heading("HOW TO KEEP IT")
            } else {
                heading("HOW TO RAISE IT")
            }
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(index + 1)")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.title)
                            .font(.system(.headline, design: .rounded))
                        Text(step.detail)
                            .font(.system(.subheadline, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if let navigation {
                Button {
                    navigation.tab = .plan
                } label: {
                    Text(hasPlan ? "Open your plan" : "Pick a training plan")
                        .font(.system(.headline, design: .rounded))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 4)
            }
        }
    }

    // MARK: - Chart

    private var chartCard: some View {
        card {
            heading("LAST 12 MONTHS")
            Group {
                if isLoading && snapshots.isEmpty {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 220)
                } else if snapshots.isEmpty {
                    emptyState
                } else {
                    chart
                    if standing != nil {
                        Label {
                            Text("Average range for your age")
                        } icon: {
                            Image(systemName: "square.fill").foregroundStyle(Color.secondary.opacity(0.35))
                        }
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var chart: some View {
        Chart {
            if let range = standing?.range {
                RectangleMark(
                    yStart: .value("Average from", max(range.lower, yScaleDomain.lowerBound)),
                    yEnd: .value("Average to", min(range.upper, yScaleDomain.upperBound))
                )
                .foregroundStyle(Color.secondary.opacity(0.18))
                .accessibilityHidden(true)
            }
            ForEach(snapshots, id: \.date) { snap in
                LineMark(
                    x: .value("Date", snap.date),
                    y: .value("VO₂ Max", snap.value)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(BrandPalette.fitness)

                PointMark(
                    x: .value("Date", snap.date),
                    y: .value("VO₂ Max", snap.value)
                )
                .foregroundStyle(BrandPalette.fitness)
                .symbolSize(24)
            }
        }
        .chartYScale(domain: yScaleDomain)
        .chartYAxis {
            AxisMarks(position: .leading)
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 6)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.month(.abbreviated))
            }
        }
        .frame(height: 240)
    }

    /// The readings with some room, stretched to the edge of the average
    /// range the runner is heading for.
    private var yScaleDomain: ClosedRange<Double> {
        let values = snapshots.map(\.value)
        guard var lo = values.min(), var hi = values.max() else { return 30...60 }
        if let standing {
            lo = min(lo, standing.range.upper)
            hi = max(hi, standing.range.lower)
        }
        let pad = max(2.0, (hi - lo) * 0.15)
        return (lo - pad)...(hi + pad)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "lungs")
                .scaledFont(size: 36)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(.secondary)
            Text("No VO₂ max data yet")
                .font(.system(.headline, design: .rounded))
            Text("Apple Watch records VO₂ max during outdoor walks and runs of 20+ minutes. Take a few outdoor runs and your number will appear here.")
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 240)
    }

    // MARK: - What it means

    private var explanationCard: some View {
        card {
            heading("WHAT IT MEANS")
            Text("VO₂ max is the most oxygen your body can use per minute at full effort, for each kilogram you weigh. The higher it is, the longer and faster you can run before you tire.")
                .font(.system(.body, design: .rounded))
            Text("It climbs when you run regularly and falls when you skip weeks. One reading up or down means little; weeks in one direction mean a lot.")
                .font(.system(.body, design: .rounded))
            if navigation != nil {
                Text("Runlark reads the trend of your last 4 weeks, once there are at least 3 readings over 2 weeks. A falling trend adds 15% to today's target, a flat one 10%, a rising one nothing. Skipped days, recovery and readiness still apply on top.")
                    .font(.system(.body, design: .rounded))
            }
        }
    }

    // MARK: - Shared pieces

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .fixedSize(horizontal: false, vertical: true)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: CornerRadius.card, style: .continuous))
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(.caption, design: .rounded, weight: .semibold))
            .kerning(1.2)
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }

    // MARK: - Derived data

    private var latestValueText: String {
        snapshots.last.map { number($0.value) } ?? "--"
    }

    /// The trend as the push engine reads it. Nil while loading, with no
    /// readings, or when the last reading is too old to have one.
    private var trendLabel: (text: String, icon: String, color: Color)? {
        guard !isLoading, !snapshots.isEmpty, staleNote == nil else { return nil }
        switch trend {
        case .declining(let slope):
            return (String(localized: "Falling \(abs(slope).formatted(.number.precision(.fractionLength(2)))) a week over 4 weeks"), "arrow.down.right", BrandPalette.stopText)
        case .plateau:
            return (String(localized: "Flat over the last 4 weeks"), "arrow.right", .secondary)
        case .improving(let slope):
            return (String(localized: "Rising \(slope.formatted(.number.precision(.fractionLength(2)))) a week over 4 weeks"), "arrow.up.right", BrandPalette.goodText)
        case nil:
            return (String(localized: "No clear trend yet: too few readings, or too scattered"), "ellipsis", .secondary)
        }
    }

    /// Once the last reading is three weeks old: the watch measures only on
    /// outdoor walks and runs, so the number stops moving when they do.
    private var staleNote: String? {
        guard let last = snapshots.last?.date,
              let days = Calendar.current.dateComponents([.day], from: last, to: Date()).day, days >= 21
        else { return nil }
        let measured = String(localized: "Last measured \(days) days ago.")
        guard trainingBreak != nil else { return measured }
        return measured + " " + String(localized: "You haven't run since, so today's number is probably lower.")
    }

    // MARK: - Loading

    private func load() async {
        #if DEBUG
        if let sample = Self.previewData {
            show(sample.snapshots)
            (userAge, healthSex) = (sample.age, sample.sex)
            runs = sample.runs
            (trainingBreak, isLoading) = (TrainingBreak(days: sample.daysOff), false)
            return
        }
        #endif
        isLoading = true
        let health = HealthKitService.shared
        healthSex = health.userSex()
        // First paint from cache if available so the chart is never empty.
        let cached = await HealthDataCache.shared.load()
        if let cached {
            userAge = cached.userAge ?? health.userAge()
            healthSex = healthSex ?? cached.userSex
            show(cached.runs, lastRunBeforeToday: cached.lastRunBeforeToday)
            show(cached.vo2Max)
        }
        if runs.isEmpty {
            show(await health.fetchRuns(daysBack: 90), lastRunBeforeToday: cached?.lastRunBeforeToday)
        }
        let fresh = await health.fetchVO2Max(daysBack: 365)
        if !fresh.isEmpty || snapshots.isEmpty { show(fresh) }
        userAge = health.userAge() ?? userAge
        isLoading = false
    }

    private func show(_ runs: [RunRecord], lastRunBeforeToday: Date?) {
        self.runs = runs
        let ranToday = runs.contains { Calendar.current.isDateInToday($0.startDate) }
        trainingBreak = ranToday ? nil : TrainingBreak(days: TrainingBreak.daysOff(
            runs: runs, lastRunBeforeToday: lastRunBeforeToday, today: Date()))
    }

    private func show(_ readings: [VO2MaxSnapshot]) {
        snapshots = readings
        trend = PushTargetEngine().vo2MaxTrend(readings, asOf: Date())
        drop = VO2MaxDrop.find(in: readings)
    }

    #if DEBUG
    /// Set by previews in place of the Health reads.
    static var previewData: (snapshots: [VO2MaxSnapshot], age: Int?, sex: ReferenceSex?, daysOff: Int?, runs: [RunRecord])?
    #endif
}

/// Three zones, the average range in the middle half, with the runner's
/// value marked on them.
private struct RangeBar: View {
    let standing: VO2MaxStanding
    let tint: Color

    @ScaledMetric(relativeTo: .caption) private var labelRow: CGFloat = 18

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .topLeading) {
                HStack(spacing: 3) {
                    zone(.below).frame(width: width * 0.25 - 2)
                    zone(.average)
                    zone(.above).frame(width: width * 0.25 - 2)
                }
                .frame(height: 14)
                .offset(y: 7)
                Circle()
                    .fill(tint)
                    .strokeBorder(Color(.secondarySystemGroupedBackground), lineWidth: 3)
                    .frame(width: 28, height: 28)
                    .position(x: width * standing.barFraction, y: 14)
                bound(standing.range.lower).position(x: width * 0.25, y: 34 + labelRow / 2)
                bound(standing.range.upper).position(x: width * 0.75, y: 34 + labelRow / 2)
                Text("Average")
                    .font(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .frame(width: width * 0.3)
                    .position(x: width * 0.5, y: 34 + labelRow / 2)
            }
        }
        .frame(height: 36 + labelRow)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Average range")
        .accessibilityValue("\(text(standing.range.lower)) to \(text(standing.range.upper)). Yours is \(text(standing.value)).")
    }

    private func zone(_ position: VO2MaxStanding.Position) -> some View {
        Capsule().fill(position == standing.position ? tint.opacity(0.45) : Color(.tertiarySystemFill))
    }

    private func bound(_ value: Double) -> some View {
        Text(text(value))
            .font(.system(.caption, design: .rounded, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
    }

    private func text(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }
}

#if DEBUG
#Preview("VO₂ max (below, falling, 28 days off)") {
    VO2MaxDetailView.previewData = (VO2MaxSnapshot.samplesFalling, 44, .male, 28, RunRecord.samplesEvery(3, from: 28))
    return NavigationStack { VO2MaxDetailView() }
        .environment(AppNavigation())
}

#Preview("VO₂ max (above)") {
    VO2MaxDetailView.previewData = (VO2MaxSnapshot.samples, 44, .male, nil, RunRecord.samplesEvery(2, from: 1))
    return NavigationStack { VO2MaxDetailView() }
        .environment(AppNavigation())
}

#Preview("VO₂ max (no sex in Health)") {
    VO2MaxDetailView.previewData = (VO2MaxSnapshot.samples, 44, nil, nil, RunRecord.samplesEvery(6, from: 2))
    return NavigationStack { VO2MaxDetailView() }
        .environment(AppNavigation())
}
#endif
