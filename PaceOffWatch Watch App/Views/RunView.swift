// RunView.swift
// The run in progress, laid out as Apple's Workout app has taught people:
// the controls one swipe to the left, the numbers in front, more numbers
// under the Digital Crown.

import SwiftUI

struct RunView: View {

    let metrics: RunMetrics
    let guide: RunGuide
    let isPaused: Bool
    let elapsed: (Date) -> TimeInterval
    let onPauseResume: () -> Void
    let onEnd: () -> Void
    let onDiscard: () -> Void

    private enum Page { case controls, numbers }
    @State private var page: Page = .numbers

    var body: some View {
        TabView(selection: $page) {
            RunControls(isPaused: isPaused, onPauseResume: onPauseResume, onEnd: onEnd, onDiscard: onDiscard)
                .tag(Page.controls)
            TabView {
                RunNumbers(metrics: metrics, guide: guide, isPaused: isPaused, elapsed: elapsed)
                RunForm(metrics: metrics)
            }
            .tabViewStyle(.verticalPage)
            .tag(Page.numbers)
        }
        .tabViewStyle(.page)
        .onChange(of: isPaused) { _, _ in page = .numbers }
    }
}

// MARK: - Numbers

private struct RunNumbers: View {

    let metrics: RunMetrics
    let guide: RunGuide
    let isPaused: Bool
    let elapsed: (Date) -> TimeInterval

    private var units: UnitFormatter { .runner }
    private func position(at date: Date) -> RunGuide.Position {
        guide.position(atMeters: metrics.distanceMeters, seconds: elapsed(date))
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .scenePadding(.horizontal)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 4) {
            if guide.isTimed, guide.steps.count > 1 {
                timedStep
            } else {
                stepAndPace
            }

            Text("\(units.numberTwoDecimals(metrics.distanceMeters)) \(units.unit.symbol)")
                .font(.system(.title2, design: .rounded, weight: .semibold))
                .monospacedDigit()

            ViewThatFits(in: .horizontal) {
                HStack { clock; Spacer(); heart }
                VStack(alignment: .leading) { clock; heart }
            }
            .font(.system(.title3, design: .rounded, weight: .medium))
            .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A run and walk session: whether to run or walk, and for how long, is
    /// all that matters. There's no pace to hit.
    private var timedStep: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 0) {
                switch position(at: context.date) {
                case .timedStep(let index, let remaining) where !isPaused:
                    HStack(alignment: .firstTextBaseline) {
                        Text(guide.steps[index].label)
                            .font(.system(.title3, design: .rounded, weight: .semibold))
                            .foregroundStyle(guide.steps[index].isWalk == true ? Color.secondary : Color.orange)
                        Spacer(minLength: 4)
                        if let rep = guide.rep(at: index) {
                            Text("\(rep.number) of \(rep.count)")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(RunClock.text(remaining.rounded(.up), showsSeconds: context.cadence <= .seconds))
                        .scaledFont(size: 52, weight: .bold, design: .rounded)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                default:
                    StepLine(position: position(at: context.date), guide: guide, isPaused: isPaused, units: units)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder
    private var stepAndPace: some View {
        // A run by time counts down with the clock; the others move with
        // the distance.
        if !guide.isTimed {
            StepLine(position: position(at: .now), guide: guide, isPaused: isPaused, units: units)
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                StepLine(position: position(at: context.date), guide: guide, isPaused: isPaused, units: units,
                         showsSeconds: context.cadence <= .seconds)
            }
        }

        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(metrics.paceSecPerKm.map(units.paceNumber) ?? "-:--")
                .scaledFont(size: 44, weight: .bold, design: .rounded)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text("/\(units.unit.symbol)")
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pace")
        .accessibilityValue(metrics.paceSecPerKm.map(units.pace) ?? String(localized: "None yet"))

        verdictLine
    }

    /// Always takes its line, so nothing jumps when the verdict comes and
    /// goes.
    private var verdictLine: some View {
        Group {
            if case .step(let index, _) = position(at: .now),
               let verdict = RunGuide.verdict(secondsPerKm: metrics.paceSecPerKm, for: guide.steps[index]) {
                switch verdict {
                case .tooFast: Label("Slow down", systemImage: "arrow.down").foregroundStyle(.orange)
                case .onPace: Label("On pace", systemImage: "checkmark").foregroundStyle(.green)
                case .tooSlow: Label("Speed up", systemImage: "arrow.up").foregroundStyle(.orange)
                }
            } else {
                Text(verbatim: " ").accessibilityHidden(true)
            }
        }
        .font(.headline)
    }

    private var clock: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            // Dimmed, the screen may redraw once a minute: no stale seconds.
            Text(RunClock.text(elapsed(context.date), showsSeconds: context.cadence <= .seconds))
        }
        .accessibilityLabel("Time")
    }

    private var heart: some View {
        Label {
            Text(metrics.heartRate.map { "\(Int($0.rounded()))" } ?? "--")
                .privacySensitive()
        } icon: {
            Image(systemName: "heart.fill").foregroundStyle(.pink)
        }
        .labelStyle(.titleAndIcon)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Heart rate")
        .accessibilityValue(metrics.heartRate.map { "\(Int($0.rounded()))" } ?? String(localized: "None yet"))
    }
}

enum RunClock {
    /// "42:07", "1:02:07", or "42:--" when the seconds would be stale.
    static func text(_ elapsed: TimeInterval, showsSeconds: Bool) -> String {
        let total = max(0, Int(elapsed))
        let seconds = showsSeconds ? String(format: "%02d", total % 60) : "--"
        let minutes = (total % 3_600) / 60
        return total >= 3_600
            ? "\(total / 3_600):\(String(format: "%02d", minutes)):\(seconds)"
            : "\(minutes):\(seconds)"
    }
}

/// What the runner is on: "Run 2 of 4 · 640 m", "Easy jog · 180 m",
/// "Walk · 1:20", "3.2 km to go", "8 min to go", "Goal reached", "Paused".
private struct StepLine: View {
    let position: RunGuide.Position
    let guide: RunGuide
    let isPaused: Bool
    let units: UnitFormatter
    /// False while the dimmed screen redraws once a minute.
    var showsSeconds = true

    var body: some View {
        Group {
            if isPaused {
                Label("Paused", systemImage: "pause.fill")
            } else {
                switch position {
                case .free:
                    Text("Free run")
                case .complete:
                    Label("Goal reached", systemImage: "checkmark.circle.fill")
                case .step(let index, let remaining):
                    step(index, left: shown(remaining))
                case .timed(let remaining):
                    Text("\(Int((remaining / 60).rounded(.up))) min to go")
                case .timedStep(let index, let remaining):
                    step(index, left: RunClock.text(remaining.rounded(.up), showsSeconds: showsSeconds))
                }
            }
        }
        .font(.headline)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }

    @ViewBuilder
    private func step(_ index: Int, left: String) -> some View {
        if guide.steps.count == 1 {
            Text("\(left) to go")
        } else if let rep = guide.rep(at: index) {
            Text("Run \(rep.number) of \(rep.count) · \(left)")
        } else {
            Text("\(Text(guide.steps[index].label)) · \(left)")
        }
    }

    /// Under a kilometre in tens of metres, as a session is run; miles stay
    /// miles.
    private func shown(_ meters: Double) -> String {
        guard units.unit == .kilometers, meters < 1_000 else { return units.distanceTwoDecimals(meters) }
        return "\(Int((meters / 10).rounded(.up)) * 10) m"
    }
}

/// Running form, for the runner who looks for it.
private struct RunForm: View {
    let metrics: RunMetrics

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                FigureRow(label: "Cadence", value: metrics.cadenceSpm.map { "\(Int($0.rounded())) spm" })
                FigureRow(label: "Power", value: metrics.powerWatts.map { "\(Int($0.rounded())) W" })
                FigureRow(label: "Stride", value: metrics.strideMeters.map {
                    "\($0.formatted(.number.precision(.fractionLength(2)))) m"
                })
                FigureRow(label: "Average heart rate", value: metrics.averageHeartRate.map { "\(Int($0.rounded())) bpm" })
            }
            .scenePadding(.horizontal)
        }
    }
}

/// A label over its value; a dash while there's none.
struct FigureRow: View {
    let label: LocalizedStringKey
    let value: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(value ?? "--")
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Controls

private struct RunControls: View {
    let isPaused: Bool
    let onPauseResume: () -> Void
    let onEnd: () -> Void
    let onDiscard: () -> Void

    @State private var asksToEnd = false

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                Button(action: onPauseResume) {
                    Label(isPaused ? "Resume" : "Pause", systemImage: isPaused ? "play.fill" : "pause.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button { asksToEnd = true } label: {
                    Label("End…", systemImage: "xmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .confirmationDialog("End this run?", isPresented: $asksToEnd, titleVisibility: .visible) {
                    Button("Save Run", action: onEnd)
                    Button("Discard Run", role: .destructive, action: onDiscard)
                    Button("Keep Running", role: .cancel) {}
                }
            }
            .scenePadding(.horizontal)
        }
    }
}

#if DEBUG
#Preview("Third rep") {
    SampleScreen(name: .run)
}

#Preview("Paused") {
    SampleScreen(name: .paused)
}
#endif
