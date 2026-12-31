// TrainingPlanReconciler.swift
// Keeps the active training plan honest against fresh Apple Health data.
// Two jobs, both pure so the background task and the foreground refresh
// share one implementation:
//
//   1. `todayStatus` — what does the plan prescribe today, and did the
//      runner already do it? Drives plan-aware notification scheduling
//      and the cached state the widget reads.
//   2. `retunedPlan` — when the runner's fitness (VDOT) has drifted from
//      the anchor the plan's paces were computed against, rebuild the
//      pace bands of the *remaining* weeks. Structure, distances, and
//      completed weeks are never touched — only the sec/km targets move.
//
// No I/O, no HealthKit — callers hand in runs and a resolved VDOT.

import Foundation

// MARK: - Today's plan status

public struct PlanDayStatus: Sendable, Equatable {
    /// Today's prescribed workout, or nil when the plan doesn't cover today
    /// (before start, after the final week).
    public let workout: Workout?
    /// True when a run recorded today covers the prescription (within
    /// `TrainingPlanReconciler.completionFraction` of the distance).
    public let isCompleted: Bool
    /// Today's strength session, if the plan has one today.
    public let strength: StrengthSession?
    /// True when a strength workout recorded today covers the session.
    public let isStrengthCompleted: Bool
    /// True when the last run was before yesterday and the plan had rest on
    /// every day since, so no planned run was missed.
    public let onlyRestSinceLastRun: Bool

    /// No run planned today (a strength session may be).
    public var isRestDay: Bool { workout?.kind == .rest }

    public init(workout: Workout?, isCompleted: Bool, strength: StrengthSession? = nil,
                isStrengthCompleted: Bool = false, onlyRestSinceLastRun: Bool = false) {
        self.workout = workout
        self.isCompleted = isCompleted
        self.strength = strength
        self.isStrengthCompleted = strength != nil && isStrengthCompleted
        self.onlyRestSinceLastRun = onlyRestSinceLastRun
    }

    /// Today's strength session while it's still to do.
    public var pendingStrength: StrengthSession? { isStrengthCompleted ? nil : strength }
}

// MARK: - Reconciler

public struct TrainingPlanReconciler: Sendable {

    /// A run counts as "did the planned workout" at ≥85% of the prescribed
    /// distance — close enough that nagging the runner would be noise.
    static let completionFraction = 0.85

    /// VDOT points of drift before a plan's paces are considered stale.
    /// Below this the difference is inside the pace bands' tolerance anyway.
    static let vdotDriftThreshold = 1.0

    private let vdotCalc = VDOTCalculator()

    public init() {}

    // MARK: Today

    /// What the plan asks for today and whether the day's runs satisfied it.
    /// The longest run of the day is the one measured against the plan —
    /// same disambiguation TodayViewModel uses for the "you ran today" card.
    public func todayStatus(plan: TrainingPlan,
                            runs: [RunRecord],
                            strengthWorkouts: [StrengthWorkout] = [],
                            today: Date = Date()) -> PlanDayStatus {
        guard let day = plan.todayDay(today: today) else {
            return PlanDayStatus(workout: nil, isCompleted: false)
        }
        let workout = day.workout
        let strengthDone = Self.coversStrength(strengthWorkouts, on: today)
        guard workout.kind != .rest, workout.distanceMeters > 0 else {
            return PlanDayStatus(workout: workout, isCompleted: false, strength: day.strength,
                                 isStrengthCompleted: strengthDone)
        }
        let cal = Calendar.current
        let todayRuns = runs.filter { cal.isDate($0.startDate, inSameDayAs: today) }
        let done: Bool
        if let session = workout.runWalk {
            done = todayRuns.contains { $0.durationSeconds >= session.doneSeconds }
        } else {
            done = (todayRuns.map(\.distanceMeters).max() ?? 0) >= workout.distanceMeters * Self.completionFraction
        }
        return PlanDayStatus(workout: workout, isCompleted: done, strength: day.strength,
                             isStrengthCompleted: strengthDone,
                             onlyRestSinceLastRun: Self.onlyRest(in: plan, sinceLastOf: runs, today: today))
    }

    /// Whether the days between the last run before today and today were
    /// all rest in the plan. False with no day between, or no earlier run.
    static func onlyRest(in plan: TrainingPlan, sinceLastOf runs: [RunRecord], today: Date) -> Bool {
        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: today)
        guard let lastRun = runs.map(\.startDate).filter({ $0 < startOfToday }).max() else { return false }
        let gap = cal.dateComponents([.day], from: cal.startOfDay(for: lastRun), to: startOfToday).day ?? 0
        guard gap > 1 else { return false }
        return (1..<gap).allSatisfy { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: startOfToday),
                  // Midday, so the plan's own calendar lands on the same day.
                  let midday = cal.date(byAdding: .hour, value: 12, to: day)
            else { return false }
            return plan.todayWorkout(today: midday)?.kind == .rest
        }
    }

    /// A strength workout counts once it's this long, so a session started
    /// by mistake doesn't tick the day off.
    static let strengthMinimumSeconds: Double = 10 * 60

    /// Whether a strength workout started on `day` and lasted at least
    /// `strengthMinimumSeconds`.
    static func coversStrength(_ workouts: [StrengthWorkout], on day: Date) -> Bool {
        let cal = Calendar.current
        return workouts.contains {
            cal.isDate($0.startDate, inSameDayAs: day) && $0.durationSeconds >= strengthMinimumSeconds
        }
    }

    // MARK: Before the start

    /// A plan built for a far-off race starts later (`startsLater`), and
    /// until it does nothing of it has been run. So it's rebuilt from the
    /// runner as they are now: paces from today's VDOT and week 1 from
    /// their longest recent run, for the same race day, keeping its
    /// identity. Returns nil once the plan has started (from then on
    /// `retunedPlan` re-paces it), or when the rebuild changes nothing.
    public func rebuiltBeforeStart(_ plan: TrainingPlan,
                                   vo2Max: Double?,
                                   personalBest: PersonalBest?,
                                   bestEfforts: [BestEffort] = [],
                                   recentLongestRunMeters: Double?,
                                   today: Date = Date()) -> TrainingPlan? {
        guard plan.startsLater(today: today) else { return nil }
        let fresh = TrainingPlanGenerator().generate(TrainingPlanInputs(
            goal: plan.goal,
            tier: plan.tier,
            longRunDay: plan.longRunDay,
            vo2Max: vo2Max,
            personalBest: personalBest,
            bestEfforts: bestEfforts,
            goalDate: plan.lastDay,
            recentLongestRunMeters: recentLongestRunMeters,
            crossTraining: plan.crossTraining,
            today: today
        ))
        guard fresh.weeks != plan.weeks
                || fresh.vdot != plan.vdot
                || fresh.startDate != plan.startDate
        else { return nil }
        return TrainingPlan(
            id: plan.id,
            goal: plan.goal,
            tier: plan.tier,
            longRunDay: plan.longRunDay,
            weeks: fresh.weeks,
            vdot: fresh.vdot,
            usedBeginnerDefault: fresh.usedBeginnerDefault,
            createdAt: plan.createdAt,
            startDate: fresh.startDate,
            crossTraining: plan.crossTraining,
            paceSource: fresh.paceSource
        )
    }

    // MARK: Retune

    /// Rebuild the remaining weeks' pace bands around `newVDOT`. Returns nil
    /// when there's nothing to do: the plan is over, or the drift from the
    /// plan's anchor VDOT is inside `vdotDriftThreshold`. A plan that was
    /// generated from the beginner-default fallback retunes on any real
    /// VDOT, drift regardless — its paces were never the runner's to begin
    /// with.
    ///
    /// Weeks strictly before the current one keep their original workouts —
    /// history shouldn't rewrite itself. `id` and `createdAt` are preserved
    /// so week indexing and identity stay stable.
    public func retunedPlan(_ plan: TrainingPlan,
                            toVDOT newVDOT: Double,
                            source: PaceSource? = nil,
                            today: Date = Date()) -> TrainingPlan? {
        // A run and walk plan has no paces.
        guard plan.runWalk == nil, let currentWeek = plan.currentWeekIndex(today: today) else { return nil }
        let drift = abs(newVDOT - plan.vdot)
        guard plan.usedBeginnerDefault || drift >= Self.vdotDriftThreshold else { return nil }

        let weeks = plan.weeks.map { week -> TrainingWeek in
            guard week.index - 1 >= currentWeek else { return week }
            let days = week.days.map { day in
                TrainingDay(weekday: day.weekday,
                            workout: retuned(day.workout, vdot: newVDOT),
                            strength: day.strength)
            }
            return TrainingWeek(index: week.index, days: days)
        }

        return TrainingPlan(
            id: plan.id,
            goal: plan.goal,
            tier: plan.tier,
            longRunDay: plan.longRunDay,
            weeks: weeks,
            vdot: newVDOT,
            usedBeginnerDefault: false,
            createdAt: plan.createdAt,
            startDate: plan.startDate,
            crossTraining: plan.crossTraining,
            paceSource: source ?? plan.paceSource
        )
    }

    /// Recompute one workout's pace band from a new VDOT. Kind, distance,
    /// and notes are untouched. The intensity/tolerance mapping mirrors
    /// `TrainingPlanGenerator.materialise` exactly (strides are paced at
    /// easy effort there, not at `TrainingIntensity.forKind`'s interval),
    /// so a retuned plan is indistinguishable from one freshly generated
    /// at the new VDOT.
    func retuned(_ workout: Workout, vdot: Double) -> Workout {
        let fraction: Double
        let tolerance: Double
        switch workout.kind {
        case .rest, .race, .runWalk:
            // None carries a pace band.
            return workout
        case .easy, .long, .strides:
            fraction = TrainingIntensity.easy.fractionOfVDOT
            tolerance = TrainingIntensity.easy.paceToleranceSec
        case .marathonPace:
            fraction = TrainingIntensity.marathon.fractionOfVDOT
            tolerance = TrainingIntensity.marathon.paceToleranceSec
        case .tempo, .threshold:
            fraction = TrainingIntensity.threshold.fractionOfVDOT
            tolerance = TrainingIntensity.threshold.paceToleranceSec
        case .interval:
            fraction = TrainingIntensity.interval.fractionOfVDOT
            tolerance = TrainingIntensity.interval.paceToleranceSec
        }
        let pace = vdotCalc.paceSecPerKm(vdot: vdot, fractionOfVDOT: fraction)
        return Workout(
            kind: workout.kind,
            distanceMeters: workout.distanceMeters,
            paceMinSecPerKm: pace - tolerance,
            paceMaxSecPerKm: pace + tolerance,
            notes: workout.notes
        )
    }
}
