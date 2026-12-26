// RunWalk.swift
// The way in and the way back: two plans of timed run and walk sessions,
// "Start running" for someone who can't run 5 km yet and "Back to running"
// after a month or more away. Both climb the same nine weeks, from
// one-minute runs to 30 minutes without a walk break, three sessions a
// week. No distance and no pace: "a pace you can talk at".
//
// The plan is an ordinary `TrainingPlan` whose workouts carry a
// `RunWalkSession`, so Today, the pushes, the widget and the watch show it
// like any other. What differs is the calendar: a week ends when its three
// sessions are done, not when Sunday comes. `RunWalkProgress` keeps which
// week began on which day. Pure and Sendable.

import Foundation

// MARK: - Session

/// One timed session: a walk to warm up, runs with a walk between each, and
/// a walk to finish.
public struct RunWalkSession: Codable, Equatable, Sendable {
    public let warmUpSeconds: Int
    public let runs: Int
    public let runSeconds: Int
    /// The walk between two runs. No walk follows the last one: the
    /// cool-down does.
    public let walkSeconds: Int
    public let coolDownSeconds: Int

    public init(warmUpSeconds: Int = 300, runs: Int, runSeconds: Int, walkSeconds: Int,
                coolDownSeconds: Int = 300) {
        self.warmUpSeconds = warmUpSeconds
        self.runs = max(1, runs)
        self.runSeconds = runSeconds
        self.walkSeconds = walkSeconds
        self.coolDownSeconds = coolDownSeconds
    }

    /// The runs and the walks between them, warm-up and cool-down left out.
    public var mainSeconds: Int { runs * runSeconds + (runs - 1) * walkSeconds }
    public var totalSeconds: Int { warmUpSeconds + mainSeconds + coolDownSeconds }
    public var runningSeconds: Int { runs * runSeconds }

    /// How long a run in Health has to be to count as this session. Many
    /// runners start the watch after the warm-up and stop it before the
    /// cool-down, so only the part between has to be there.
    public var doneSeconds: Double { Double(mainSeconds) * MinimumDay.completionFraction }

    /// The session with at most `share` of its running, for a red day:
    /// fewer runs, or a shorter one when there's only one.
    public func cut(to share: Double) -> RunWalkSession {
        let kept = runs > 1 ? max(1, Int((Double(runs) * share + 1e-9).rounded(.down))) : 1
        let seconds = runs > 1 ? runSeconds
            : max(60, Int((Double(runSeconds) * share / 60 + 1e-9).rounded(.down)) * 60)
        return RunWalkSession(warmUpSeconds: warmUpSeconds, runs: kept, runSeconds: seconds,
                              walkSeconds: walkSeconds, coolDownSeconds: coolDownSeconds)
    }

    // MARK: Text

    /// "29 min · 6 × 90 s run, 2 min walk", "30 min · 20 min run".
    public var summary: String {
        let total = Int((Double(totalSeconds) / 60).rounded())
        return String(localized: "\(total) min · \(structure)")
    }

    /// "6 × 90 s run, 2 min walk", "20 min run".
    public var structure: String {
        let run = Self.text(seconds: runSeconds)
        return runs == 1
            ? String(localized: "\(run) run")
            : String(localized: "\(runs) × \(run) run, \(Self.text(seconds: walkSeconds)) walk")
    }

    public var notes: String {
        String(localized: "Walk \(Self.text(seconds: warmUpSeconds)) first and \(Self.text(seconds: coolDownSeconds)) at the end. Run at a pace you can talk at.")
    }

    /// "2 min", or "90 s" when it isn't whole minutes.
    public static func text(seconds: Int) -> String {
        seconds % 60 == 0 ? String(localized: "\(seconds / 60) min") : String(localized: "\(seconds) s")
    }

    // MARK: Distance

    /// Only for the places that need some distance, never shown: an easy
    /// 7:00/km run and a brisk 12:00/km walk.
    static let runSecondsPerKm = 420.0
    static let walkSecondsPerKm = 720.0

    static func meters(seconds: Int, walking: Bool) -> Double {
        (Double(seconds) / (walking ? walkSecondsPerKm : runSecondsPerKm) * 1000).rounded()
    }

    public var estimatedMeters: Double {
        Self.meters(seconds: runningSeconds, walking: false)
            + Self.meters(seconds: totalSeconds - runningSeconds, walking: true)
    }

    // MARK: Steps

    /// The steps a watch runs, each ending by time.
    var blocks: WorkoutBlocks {
        func step(_ purpose: WorkoutStep.Purpose, _ seconds: Int, walking: Bool) -> WorkoutStep {
            WorkoutStep(purpose: purpose, distanceMeters: Self.meters(seconds: seconds, walking: walking),
                        durationSeconds: Double(seconds), isWalk: walking)
        }
        let run = step(.work, runSeconds, walking: false)
        var blocks: [WorkoutBlock] = []
        if runs > 1 {
            blocks.append(WorkoutBlock(iterations: runs - 1, steps: [run, step(.recovery, walkSeconds, walking: true)]))
        }
        blocks.append(WorkoutBlock(iterations: 1, steps: [run]))
        return WorkoutBlocks(kind: .runWalk, warmUp: step(.warmUp, warmUpSeconds, walking: true),
                             blocks: blocks, coolDown: step(.coolDown, coolDownSeconds, walking: true))
    }
}

// MARK: - Progress

/// The two timed plans.
public enum RunWalkGoal: String, Codable, Sendable, CaseIterable, Identifiable {
    case startRunning
    case backToRunning

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .startRunning:  return String(localized: "Start running")
        case .backToRunning: return String(localized: "Back to running")
        }
    }

    public var blurb: String {
        switch self {
        case .startRunning:
            return String(localized: "Never run, or can't run 5 km yet. Short runs with walk breaks, up to 30 minutes without stopping.")
        case .backToRunning:
            return String(localized: "After a month or more away. Starts from what you ran lately, with walk breaks, and builds back to 30 minutes.")
        }
    }
}

/// Which of the plan's weeks began on which day.
public struct RunWalkProgress: Codable, Equatable, Sendable {

    public struct Stage: Codable, Equatable, Sendable {
        /// 0-based into the plan's weeks; one past the last once the plan
        /// is finished.
        public let week: Int
        /// The start of the stage's first day.
        public let startedOn: Date
        /// The plan went back to this week because the runner was away.
        public let afterBreak: Bool

        public init(week: Int, startedOn: Date, afterBreak: Bool = false) {
            self.week = week
            self.startedOn = startedOn
            self.afterBreak = afterBreak
        }
    }

    public let goal: RunWalkGoal
    /// Oldest first. The last one can begin tomorrow, when today's session
    /// completed its week.
    public let stages: [Stage]

    public init(goal: RunWalkGoal, stages: [Stage]) {
        self.goal = goal
        self.stages = stages
    }

    /// The stage `day` falls in, nil before the plan began.
    public func stage(on day: Date, calendar: Calendar = .current) -> Stage? {
        stages.last { calendar.startOfDay(for: $0.startedOn) <= calendar.startOfDay(for: day) }
    }

    func adding(_ stage: Stage) -> RunWalkProgress {
        // A stage that never got a day of its own gives way.
        RunWalkProgress(goal: goal, stages: stages.filter { $0.startedOn < stage.startedOn } + [stage])
    }
}

// MARK: - Making the plan

public enum RunWalkPlanner {

    public static let sessionsPerWeek = 3

    /// The nine weeks: three equal sessions each. Running time grows by a
    /// third at most from one week to the next.
    public static let weeks: [RunWalkSession] = [
        RunWalkSession(runs: 7, runSeconds: 60, walkSeconds: 90),
        RunWalkSession(runs: 6, runSeconds: 90, walkSeconds: 120),
        RunWalkSession(runs: 4, runSeconds: 180, walkSeconds: 120),
        RunWalkSession(runs: 3, runSeconds: 300, walkSeconds: 120),
        RunWalkSession(runs: 2, runSeconds: 480, walkSeconds: 180),
        RunWalkSession(runs: 2, runSeconds: 600, walkSeconds: 180),
        RunWalkSession(runs: 1, runSeconds: 1_200, walkSeconds: 0),
        RunWalkSession(runs: 1, runSeconds: 1_500, walkSeconds: 0),
        RunWalkSession(runs: 1, runSeconds: 1_800, walkSeconds: 0),
    ]

    /// "Back to running" begins at the week that asks for at most this
    /// share of the longest recent run: that run was before the break.
    static let returnShare = 0.5
    /// And never later than this week (0-based), so at least four remain.
    static let latestStart = 5

    /// The week (0-based) a plan begins at. `longestRunSeconds` is the
    /// longest run in Health in the last 90 days, nil or 0 without one.
    public static func startWeek(_ goal: RunWalkGoal, longestRunSeconds: Double?) -> Int {
        guard goal == .backToRunning, let longest = longestRunSeconds else { return 0 }
        return weeks[...latestStart].lastIndex { Double($0.runningSeconds) <= longest * returnShare } ?? 0
    }

    /// The longest run of the 90 days before `today`, in seconds; 0 without one.
    public static func longestRunSeconds(in runs: [RunRecord], today: Date = Date(),
                                         calendar: Calendar = .current) -> Double {
        guard let earliest = calendar.date(byAdding: .day, value: -90, to: calendar.startOfDay(for: today)) else { return 0 }
        return runs.filter { $0.startDate >= earliest }.map(\.durationSeconds).max() ?? 0
    }

    /// From this many days without a run the picker leads with these plans.
    public static let suggestedFromDays = 28

    /// The plan to put first: "Start running" when no run is known, "Back
    /// to running" after a month away, nil for someone who runs.
    public static func suggestion(runs: [RunRecord], lastRunBeforeToday: Date?, today: Date = Date(),
                                  calendar: Calendar = .current) -> RunWalkGoal? {
        guard !runs.isEmpty || lastRunBeforeToday != nil else { return .startRunning }
        if runs.contains(where: { calendar.isDate($0.startDate, inSameDayAs: today) }) { return nil }
        let days = TrainingBreak.daysOff(runs: runs, lastRunBeforeToday: lastRunBeforeToday, today: today, calendar: calendar)
        return (days ?? 0) >= suggestedFromDays ? .backToRunning : nil
    }

    /// The session days: `anchor` and every other day from it, so there's
    /// always a day off between two. Sunday gives Tuesday, Thursday, Sunday.
    public static func sessionDays(anchor: Weekday) -> [Weekday] {
        let slots = [0, 2, 4].map { (anchor.rawValue + $0) % 7 }
        return Weekday.allCases.filter { slots.contains($0.rawValue) }
    }

    /// "Tue, Thu, Sun".
    public static func sessionDaysText(anchor: Weekday) -> String {
        sessionDays(anchor: anchor).map(\.shortName).joined(separator: ", ")
    }

    public static func plan(_ goal: RunWalkGoal, anchor: Weekday, longestRunSeconds: Double? = nil,
                            today: Date = Date(), calendar: Calendar = .current) -> TrainingPlan {
        let days = sessionDays(anchor: anchor)
        let trainingWeeks = weeks.enumerated().map { index, session in
            TrainingWeek(index: index + 1, days: Weekday.allCases.map {
                TrainingDay(weekday: $0, workout: days.contains($0) ? Workout(session) : .rest)
            })
        }
        let first = RunWalkProgress.Stage(week: startWeek(goal, longestRunSeconds: longestRunSeconds),
                                          startedOn: calendar.startOfDay(for: today))
        return TrainingPlan(goal: .fiveK, tier: .easy, longRunDay: anchor, weeks: trainingWeeks,
                            vdot: TrainingPlanGenerator.beginnerVDOTFallback, usedBeginnerDefault: true,
                            createdAt: today, runWalk: RunWalkProgress(goal: goal, stages: [first]))
    }
}

extension Workout {
    /// A timed session as a plan's workout.
    public init(_ session: RunWalkSession) {
        self.init(kind: .runWalk, distanceMeters: session.estimatedMeters,
                  paceMinSecPerKm: 0, paceMaxSecPerKm: 0, notes: session.notes, runWalk: session)
    }
}

extension TrainingWeek {
    private var runWalkSession: RunWalkSession? { days.compactMap(\.workout.runWalk).first }

    /// What each of a run and walk week's sessions is: "6 × 90 s run, 2 min walk".
    public var runWalkStructure: String? { runWalkSession?.structure }

    /// How long each of them takes, warm-up and cool-down included.
    public var runWalkMinutes: Int? { runWalkSession.map { Int((Double($0.totalSeconds) / 60).rounded()) } }
}

// MARK: - Moving through it

extension TrainingPlan {

    /// Every week of a run and walk plan is done. True from the last
    /// session on, the same day.
    public var isRunWalkFinished: Bool { runWalk?.stages.last.map { $0.week >= weeks.count } ?? false }

    /// The days on which `runs` did a session of the current week, up to
    /// `today`. One a day counts, whatever the weekday.
    public func runWalkDaysDone(runs: [RunRecord], today: Date = Date(),
                                calendar: Calendar = .current) -> [Date] {
        guard let stage = runWalk?.stage(on: today, calendar: calendar) else { return [] }
        return daysDone(in: stage, runs: runs, today: today, calendar: calendar)
    }

    private func daysDone(in stage: RunWalkProgress.Stage, runs: [RunRecord], today: Date,
                          calendar: Calendar) -> [Date] {
        guard weeks.indices.contains(stage.week),
              let session = weeks[stage.week].days.compactMap(\.workout.runWalk).first else { return [] }
        let first = calendar.startOfDay(for: stage.startedOn), last = calendar.startOfDay(for: today)
        let days = runs.filter { $0.durationSeconds >= session.doneSeconds }
            .map { calendar.startOfDay(for: $0.startDate) }
            .filter { $0 >= first && $0 <= last }
        return Array(Set(days).sorted().prefix(RunWalkPlanner.sessionsPerWeek))
    }

    /// The plan brought up to date with `runs`, or nil when nothing
    /// changes. A week with its three sessions done gives way to the next,
    /// from the day after the third. After two weeks or more without a run
    /// the plan goes back a week for each week away: fitness faded, and the
    /// next session shouldn't be harder than the last one the runner did.
    ///
    /// Only for runs just read from Health: an old snapshot can miss the
    /// latest run and look like a break.
    public func advancingRunWalk(runs: [RunRecord], lastRunBeforeToday: Date?, today: Date = Date(),
                                 calendar: Calendar = .current) -> TrainingPlan? {
        guard var progress = runWalk else { return nil }
        let startOfToday = calendar.startOfDay(for: today)

        while let stage = progress.stages.last, stage.week < weeks.count {
            let done = daysDone(in: stage, runs: runs, today: today, calendar: calendar)
            guard done.count == RunWalkPlanner.sessionsPerWeek, let third = done.last,
                  let next = calendar.date(byAdding: .day, value: 1, to: third) else { break }
            progress = progress.adding(.init(week: stage.week + 1, startedOn: next))
        }

        let known = runs.map(\.startDate).filter { $0 <= today } + [lastRunBeforeToday].compactMap { $0 }
        if let stage = progress.stages.last, stage.week > 0, stage.week < weeks.count, let lastRun = known.max() {
            let since = calendar.startOfDay(for: max(lastRun, stage.startedOn))
            let away = calendar.dateComponents([.day], from: since, to: startOfToday).day ?? 0
            if away >= TrainingBreak.easePlanFromDays {
                progress = progress.adding(.init(week: max(0, stage.week - away / 7),
                                                 startedOn: startOfToday, afterBreak: true))
            }
        }
        return progress == runWalk ? nil : with(progress)
    }

    /// The plan with the runner's own choice of week (0-based): the week
    /// begins again today, or tomorrow when today already has its session.
    public func movingRunWalk(toWeek week: Int, runs: [RunRecord], today: Date = Date(),
                              calendar: Calendar = .current) -> TrainingPlan? {
        guard let progress = runWalk, weeks.indices.contains(week) else { return nil }
        let startOfToday = calendar.startOfDay(for: today)
        let doneToday = runWalkDaysDone(runs: runs, today: today, calendar: calendar).contains(startOfToday)
        guard let start = doneToday ? calendar.date(byAdding: .day, value: 1, to: startOfToday) : startOfToday
        else { return nil }
        return with(progress.adding(.init(week: week, startedOn: start)))
    }

    /// The week the runner is on or about to begin (0-based), nil once the
    /// plan is finished and for every other plan.
    public var runWalkWeek: Int? {
        runWalk?.stages.last.flatMap { weeks.indices.contains($0.week) ? $0.week : nil }
    }

    private func with(_ progress: RunWalkProgress) -> TrainingPlan {
        TrainingPlan(id: id, goal: goal, tier: tier, longRunDay: longRunDay, weeks: weeks, vdot: vdot,
                     usedBeginnerDefault: usedBeginnerDefault, createdAt: createdAt, startDate: startDate,
                     crossTraining: crossTraining, paceSource: paceSource, runWalk: progress)
    }
}
