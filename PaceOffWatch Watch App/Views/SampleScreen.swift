// SampleScreen.swift
// Every watch screen with sample data, for previews and for the CI job that
// photographs them (`.github/workflows/watch-screenshots.yml`): launching
// with `-sampleScreen run` shows that one instead of the app, and
// `-sampleTextSize largest` draws it at the largest text size.

#if DEBUG
import SwiftUI
import WidgetKit

struct SampleScreen: View {

    enum Name: String {
        case today, easy, minimum, runwalk, rest, done, missing, problem
        case run, timed, walking, free, paused, summary, short, unsaved
        case complications
    }

    let name: Name

    static var requested: SampleScreen? {
        UserDefaults.standard.string(forKey: "sampleScreen").flatMap(Name.init(rawValue:)).map(SampleScreen.init)
    }

    /// The simulator can't change the watch's text size, so the screen does.
    private static var asksForLargestText: Bool {
        UserDefaults.standard.string(forKey: "sampleTextSize") == "largest"
    }

    var body: some View {
        if Self.asksForLargestText {
            screen.dynamicTypeSize(.accessibility3)
        } else {
            screen
        }
    }

    @ViewBuilder
    private var screen: some View {
        switch name {
        case .today: today(.threshold)
        case .easy: today(.easedByReadiness)
        case .minimum: today(.tenMinutes)
        case .runwalk: today(.runWalk)
        case .rest: today(.rest)
        case .done: today(.done)
        case .missing: today(nil)
        case .problem: today(.threshold, problem: .healthAccess)
        case .run: run(meters: 5_760, pace: 266, guide: RunGuide(day: .threshold))
        case .timed: run(meters: 520, pace: 392, guide: RunGuide(day: .tenMinutes), seconds: 204)
        case .walking: run(meters: 1_180, pace: 690, guide: RunGuide(day: .runWalk), seconds: 640)
        case .free: run(meters: 1_240, pace: nil, guide: RunGuide(day: nil))
        case .paused: run(meters: 5_760, pace: nil, guide: RunGuide(day: .threshold), isPaused: true)
        case .summary: summary(meters: 9_040, isSaved: true)
        case .short: summary(meters: 4_310, isSaved: true)
        case .unsaved: summary(meters: 9_040, isSaved: false)
        case .complications: complications
        }
    }

    private func today(_ day: WatchDay?, problem: WorkoutSessionManager.Problem? = nil) -> some View {
        NavigationStack {
            WatchTodayView(day: day, lastRun: nil, isStarting: false, problem: problem, onStart: {})
        }
    }

    private func run(meters: Double, pace: Double?, guide: RunGuide, isPaused: Bool = false,
                     seconds: TimeInterval = 1_687) -> some View {
        RunView(metrics: RunMetrics(distanceMeters: meters, paceSecPerKm: pace, heartRate: 168,
                                    averageHeartRate: 159, powerWatts: 287, strideMeters: 1.21, cadenceSpm: 178),
                guide: guide, isPaused: isPaused, elapsed: { _ in seconds },
                onPauseResume: {}, onEnd: {}, onDiscard: {})
    }

    private func summary(meters: Double, isSaved: Bool) -> some View {
        let start = Date()
        let seconds = meters * 0.3
        return NavigationStack {
            SummaryView(run: RunRecord(startDate: start, endDate: start.addingTimeInterval(seconds),
                                       distanceMeters: meters, durationSeconds: seconds, activeEnergyKcal: 612,
                                       averageHeartRate: 161, averagePace: 300),
                        day: .threshold, isSaved: isSaved, onDone: {})
        }
    }

    private var complications: some View {
        VStack(spacing: 8) {
            HStack {
                circular(.threshold)
                circular(.rest)
                circular(.done)
            }
            ComplicationView(day: .threshold, isDone: false, family: .accessoryRectangular)
                .frame(height: 64)
            ComplicationView(day: nil, isDone: false, family: .accessoryRectangular)
                .frame(height: 64)
        }
        .scenePadding(.horizontal)
    }

    private func circular(_ day: WatchDay) -> some View {
        ComplicationView(day: day, isDone: day.isDone, family: .accessoryCircular)
            .frame(width: 50, height: 50)
            .clipShape(Circle())
    }
}

extension WatchDay {
    static var threshold: WatchDay { session(isDone: false) }
    static var done: WatchDay { session(isDone: true) }

    private static func session(isDone: Bool) -> WatchDay {
        let easy = 330.0...350.0
        func step(_ purpose: WorkoutStep.Purpose, _ meters: Double, _ pace: ClosedRange<Double>?) -> WorkoutStep {
            WorkoutStep(purpose: purpose, distanceMeters: meters,
                        paceMinSecPerKm: pace?.lowerBound, paceMaxSecPerKm: pace?.upperBound)
        }
        let rep = step(.work, 1_000, 275...285)
        return WatchDay(
            computedAt: Date(), kind: .run, title: "Threshold", distanceMeters: 9_000,
            paceMinSecPerKm: 275, paceMaxSecPerKm: 285, voiceLine: "Four hard ones. Hold back on the first.",
            isDone: isDone, readinessLevel: .green, readinessSentence: "HRV and resting heart rate look normal.",
            blocks: WorkoutBlocks(kind: .threshold, warmUp: step(.warmUp, 2_500, easy),
                                  blocks: [WorkoutBlock(iterations: 3, steps: [rep, step(.recovery, 400, nil)]),
                                           WorkoutBlock(iterations: 1, steps: [rep])],
                                  coolDown: step(.coolDown, 1_300, easy)))
    }

    static var easedByReadiness: WatchDay {
        WatchDay(computedAt: Date(), kind: .run, title: "Easy", distanceMeters: 5_400,
                 paceMinSecPerKm: 330, paceMaxSecPerKm: 350,
                 notes: ["Readiness is red, so today's run is cut to an easy one"],
                 strengthSummary: "Kettlebell · 35 min", readinessLevel: .red,
                 readinessSentence: "HRV below your baseline and resting heart rate up.")
    }

    static var tenMinutes: WatchDay {
        WatchDay(computedAt: Date(), kind: .run, title: "Easy", distanceMeters: 1_600,
                 notes: ["You chose 10 easy minutes today, and they count"],
                 readinessLevel: .green, readinessSentence: "HRV and resting heart rate look normal.",
                 durationSeconds: MinimumDay.seconds)
    }

    static var runWalk: WatchDay {
        let session = RunWalkPlanner.weeks[2]
        return WatchDay(computedAt: Date(), kind: .run, title: WorkoutKind.runWalk.displayName,
                        distanceMeters: session.estimatedMeters,
                        voiceLine: VoiceCopy().todayCard(for: .runWalk(session.structure)),
                        blocks: session.blocks, durationSeconds: Double(session.totalSeconds))
    }

    static var rest: WatchDay {
        WatchDay(computedAt: Date(), kind: .rest, title: "Rest", voiceLine: "Recovery is training too.",
                 readinessLevel: .yellow)
    }
}
#endif
