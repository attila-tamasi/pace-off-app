// DayPrescription.swift
// The one prescription for today. On a day the training plan has a run,
// the plan's workout is the day's run, and readiness changes that workout
// instead of adding a second number beside it. A plan rest day is rest.
// Without a plan workout (no plan, a plan that hasn't started or has
// ended), the daily target from PushTargetEngine is the day's run.
//
// Pure and Sendable: Today, the pushes, the widget and Siri read the same
// value, so they can't disagree.

import Foundation

public struct DayPrescription: Sendable, Equatable {

    public enum Kind: String, Codable, Sendable {
        case run
        case rest
        /// A plan rest day for running with a strength session.
        case strength
        case race
    }

    /// Where the day's run comes from.
    public enum Source: String, Codable, Sendable {
        case plan
        case dailyTarget
    }

    /// What changed the day's run: readiness, a break, or the runner.
    public enum Adjustment: String, Codable, Sendable {
        /// Yellow: a quality session run at easy pace, same distance.
        case easedForYellow
        /// Red: an easy run of at most 60% of the plan's distance.
        case cutForRed
        /// The runner said they're unwell (`CheckIn`): no run, no strength.
        case restForUnwell
        /// Two weeks or more without a run (`TrainingBreak`): an easy run
        /// of the restart distance, whatever the plan had.
        case easedAfterBreak
        /// The runner didn't feel like it and chose ten easy minutes
        /// (`MinimumDay`), with or without a plan.
        case minimumByChoice
    }

    public let kind: Kind
    public let source: Source
    /// The kind of run to do: the plan's, or `.easy` once readiness eased
    /// it. Nil on rest and strength days and for the daily target.
    public let workoutKind: WorkoutKind?
    /// The distance to run. Nil on rest and strength days. An estimate when
    /// the run is asked for by time (`durationSeconds`).
    public let distanceMeters: Double?
    /// Pace band in seconds per km, nil when there's none to show: the
    /// daily target, a race, or an eased run on a plan without an easy band.
    public let paceMinSecPerKm: Double?
    public let paceMaxSecPerKm: Double?
    /// Set when readiness changed the plan's workout.
    public let adjustment: Adjustment?
    /// The plan's own workout, as written, on a plan day.
    public let planWorkout: Workout?
    /// Today's strength session, still to do or done.
    public let strength: StrengthSession?
    /// Whether today's run already meets the prescription
    /// (`isMet(byRunMeters:)` on the longest run today). False on rest and
    /// strength days.
    public internal(set) var isDone: Bool = false
    /// The distance the single-run cap (`SingleRunCap`) kept today's run
    /// to, when it cut it. Nil when it didn't.
    public internal(set) var cappedAtMeters: Double? = nil

    /// The time to run, when the day asks for time and not distance
    /// (`MinimumDay`, or a plan's run and walk session). What a runner reads then is the time.
    public internal(set) var durationSeconds: Double? = nil
    /// The run and walk steps of a timed plan session, as readiness left it.
    public internal(set) var runWalk: RunWalkSession? = nil
    /// Whether Today and the afternoon push offer the ten-minute minimum:
    /// a run longer than that still ahead, and no red readiness, where the
    /// answer is rest.
    public internal(set) var canBeMinimum: Bool = false
    /// Set when the heat slowed the pace band, which then is the eased one.
    public private(set) var heat: HeatEasing? = nil

    /// Red readiness keeps at most this share of the plan's distance, the
    /// factor a red day already caps the daily target at.
    public static let redDistanceFactor = PushTargetEngine.redReadinessCapFactor

    /// A plan run counts as done at this share of its distance, as in
    /// `TrainingPlanReconciler`.
    public static let planCompletionFraction = 0.85
    /// The daily target counts as hit at this share of its whole km, as
    /// Today's badge has always judged it.
    public static let targetCompletionFraction = 0.95

    public var distanceKm: Double? { distanceMeters.map { $0 / 1000 } }

    /// The distance as Today's hero shows it: "8", "10.8". Nil on rest and
    /// strength days.
    public var distanceText: String? { distanceText(in: .metric) }

    /// `distanceText` in the runner's unit: "5", "6.2".
    public func distanceText(in units: UnitFormatter) -> String? {
        durationSeconds == nil ? distanceMeters.map(units.number) : nil
    }

    /// Whole minutes to run, when the day asks for time.
    public var minutes: Int? { durationSeconds.map { Int(($0 / 60).rounded()) } }

    /// The plan run to do, as written or eased, with its pace band. Nil for
    /// the daily target, the ten-minute minimum, and on rest and strength days.
    public var runWorkout: Workout? {
        if let runWalk { return Workout(runWalk) }
        guard durationSeconds == nil, source == .plan, kind == .run || kind == .race, let distanceMeters else { return nil }
        return Workout(kind: workoutKind ?? .easy, distanceMeters: distanceMeters,
                       paceMinSecPerKm: paceMinSecPerKm ?? 0, paceMaxSecPerKm: paceMaxSecPerKm ?? 0,
                       notes: adjustment == nil ? planWorkout?.notes : nil)
    }

    /// The day on one line, for pushes and the widget: "8.0 km ·
    /// 5:25–5:45/km", "Race day · 21.1 km", "6 km" for the daily target.
    /// Nil on rest and strength days.
    public var summary: String? { summary(in: .metric) }

    /// `summary` in the runner's unit.
    public func summary(in units: UnitFormatter) -> String? {
        if let runWalk { return runWalk.summary }
        if let minutes { return String(localized: "\(minutes) min easy") }
        switch kind {
        case .rest, .strength: return nil
        case .race: return runWorkout?.headline(in: units)
        case .run: return runWorkout?.summary(in: units) ?? distanceMeters.map(units.distance)
        }
    }

    /// Why the plan's workout changed today, nil when it didn't.
    public var adjustmentNote: String? {
        switch adjustment {
        case .easedForYellow:
            let kind = planWorkout?.kind.displayName.lowercased() ?? String(localized: "session")
            return String(localized: "Readiness is yellow, so today's \(kind) runs easy")
        case .cutForRed where runWalk != nil:
            return String(localized: "Readiness is red, so today's session is shorter")
        case .cutForRed:
            return String(localized: "Readiness is red, so today's run is cut to an easy one")
        case .restForUnwell:
            return String(localized: "You said you're unwell, so today is rest")
        case .easedAfterBreak:
            return String(localized: "Two weeks or more without a run, so today restarts short and easy")
        case .minimumByChoice:
            return String(localized: "You chose \(MinimumDay.minutes) easy minutes today, and they count")
        case nil:
            return nil
        }
    }

    /// "Kept to 11 km: 10% past your longest run of the last 30 days", when
    /// the single-run cap cut today's run.
    public var capNote: String? { capNote(in: .metric) }

    public func capNote(in units: UnitFormatter) -> String? {
        cappedAtMeters.map { SingleRunCap.note(kept: units.distance($0)) }
    }

    /// Whole km without a decimal ("8"), else one decimal ("10.8").
    public static func formatKm(_ km: Double) -> String {
        let tenths = (km * 10).rounded() / 10
        return tenths == tenths.rounded() ? String(format: "%.0f", tenths) : String(format: "%.1f", tenths)
    }

    /// Whether a run of `meters` (the longest today) meets a day that asks
    /// for distance.
    public func isMet(byRunMeters meters: Double) -> Bool {
        guard durationSeconds == nil, let distanceMeters, distanceMeters > 0 else { return false }
        let share = source == .plan ? Self.planCompletionFraction : Self.targetCompletionFraction
        return meters >= distanceMeters * share
    }

    /// Whether `run` meets the day, by its time when the day asks for time.
    public func isMet(by run: RunRecord) -> Bool {
        doneSeconds.map { run.durationSeconds >= $0 } ?? isMet(byRunMeters: run.distanceMeters)
    }

    /// How long a run has to be to meet a day that asks for time.
    public var doneSeconds: Double? {
        runWalk?.doneSeconds ?? durationSeconds.map { $0 * MinimumDay.completionFraction }
    }

    // MARK: - Heat

    /// The day with its pace band slowed for the heat at `feelsLikeC`, the
    /// feels-like temperature of the run's window. Unchanged without a band
    /// or a window, in mild weather, and once the run is done.
    public func eased(forFeelsLikeC feelsLikeC: Double?) -> DayPrescription {
        isDone ? withoutHeat : eased(by: feelsLikeC.flatMap { HeatEasing(feelsLikeC: $0) })
    }

    /// The day with its pace band slowed by `heat`, done or not.
    public func eased(by heat: HeatEasing?) -> DayPrescription {
        let plain = withoutHeat
        guard plain.kind == .run, let heat, let fast = plain.paceMinSecPerKm, let slow = plain.paceMaxSecPerKm
        else { return plain }
        var day = plain.withPaces(heat.eased(fast), heat.eased(slow))
        day.heat = heat
        return day
    }

    /// The day as it is without weather.
    public var withoutHeat: DayPrescription {
        guard let heat, let fast = paceMinSecPerKm, let slow = paceMaxSecPerKm else { return self }
        return withPaces(fast / (1 + heat.slowdown), slow / (1 + heat.slowdown))
    }

    private func withPaces(_ fast: Double, _ slow: Double) -> DayPrescription {
        var day = DayPrescription(kind: kind, source: source, workoutKind: workoutKind, distanceMeters: distanceMeters,
                                  paceMinSecPerKm: fast, paceMaxSecPerKm: slow,
                                  adjustment: adjustment, planWorkout: planWorkout, strength: strength)
        day.isDone = isDone
        day.cappedAtMeters = cappedAtMeters
        day.durationSeconds = durationSeconds
        day.canBeMinimum = canBeMinimum
        return day
    }

    /// The plan's easy band for today's warm-up and cool-down, slowed like
    /// the rest of the run.
    public func easyPaceBand(in plan: TrainingPlan, today: Date) -> ClosedRange<Double>? {
        let band = Self.easyPaceBand(in: plan, today: today)
        guard let heat, let band else { return band }
        return heat.eased(band.lowerBound)...heat.eased(band.upperBound)
    }

    // MARK: - Building it

    /// Today's prescription, or nil when there's nothing to prescribe (no
    /// plan workout and no daily target, as before a first run).
    ///
    /// - Parameters:
    ///   - planStatus: today's plan status, nil without an active plan.
    ///   - readiness: today's readiness level, nil when unknown.
    ///   - target: the daily target, used when the plan has no workout today.
    ///   - easyPace: the plan's easy band this week (`easyPaceBand(in:today:)`),
    ///     for a run readiness eases.
    ///   - longestRunTodayMeters: the longest run recorded today, which sets
    ///     `isDone`.
    ///   - singleRunCapMeters: `SingleRunCap.capMeters` for today. A plan run
    ///     over it is kept to it; the race never is. The daily target comes
    ///     already capped.
    ///   - unwell: the runner said they're unwell this morning. A run or a
    ///     strength day becomes rest; the race is left to the runner.
    ///   - daysOff: `TrainingBreak.daysOff`, today's runs left out so the
    ///     day doesn't grow back once the restart run is done.
    ///   - minimumChosen: the runner chose ten easy minutes (`MinimumDay`).
    ///     A run becomes that, and the day's strength session goes; rest,
    ///     strength days and the race stay as they are.
    ///   - longestRunTodaySeconds: the longest run recorded today by time.
    ///   - units: the runner's unit. The daily target is a whole number of
    ///     it, rounded up but never above the target's cap.
    public static func make(planStatus: PlanDayStatus?,
                            readiness: ReadinessLevel?,
                            target: RunTarget?,
                            easyPace: ClosedRange<Double>?,
                            longestRunTodayMeters: Double = 0,
                            singleRunCapMeters: Double? = nil,
                            unwell: Bool = false,
                            daysOff: Int? = nil,
                            minimumChosen: Bool = false,
                            longestRunTodaySeconds: Double = 0,
                            units: UnitFormatter = .metric) -> DayPrescription? {
        var day: DayPrescription
        if let status = planStatus, let workout = status.workout {
            day = fromPlan(workout, strength: status.strength, readiness: readiness, easyPace: easyPace)
            // A run and walk plan goes back by itself after a break
            // (`advancingRunWalk`), and its steps are its own cap.
            if day.kind == .run, day.runWalk == nil, let daysOff, daysOff >= TrainingBreak.easePlanFromDays, let target,
               workout.kind.isQuality || workout.distanceMeters > target.distanceMeters {
                day = eased(workout, to: min(workout.distanceMeters, target.distanceMeters),
                            adjustment: .easedAfterBreak, strength: status.strength, easyPace: easyPace)
            }
            if day.kind == .run, day.runWalk == nil, let cap = singleRunCapMeters, let distance = day.distanceMeters,
               distance > cap + 1e-6 {
                // Rounded down to the tenth of a km the plan shows.
                let kept = ((cap + 1e-6) / 100).rounded(.down) * 100
                day = DayPrescription(kind: day.kind, source: day.source, workoutKind: day.workoutKind,
                                      distanceMeters: kept,
                                      paceMinSecPerKm: day.paceMinSecPerKm, paceMaxSecPerKm: day.paceMaxSecPerKm,
                                      adjustment: day.adjustment, planWorkout: day.planWorkout,
                                      strength: day.strength)
                day.cappedAtMeters = kept
            }
        } else if let target {
            let whole = units.wholeUnits(target.distanceMeters, capMeters: target.capMeters)
            day = DayPrescription(kind: .run, source: .dailyTarget, workoutKind: nil,
                                  distanceMeters: Double(whole) * units.unit.meters,
                                  paceMinSecPerKm: nil, paceMaxSecPerKm: nil,
                                  adjustment: nil, planWorkout: nil, strength: nil)
            if target.singleRunCapMeters != nil { day.cappedAtMeters = day.distanceMeters }
        } else {
            return nil
        }
        if unwell, day.kind == .run || day.kind == .strength {
            day = DayPrescription(kind: .rest, source: day.source, workoutKind: nil, distanceMeters: nil,
                                  paceMinSecPerKm: nil, paceMaxSecPerKm: nil,
                                  adjustment: .restForUnwell, planWorkout: day.planWorkout, strength: nil)
        }
        if day.kind == .run {
            let minimumMeters = MinimumDay.estimatedMeters(easyPace: easyPace)
            if minimumChosen {
                day = DayPrescription(kind: .run, source: day.source, workoutKind: .easy,
                                      distanceMeters: minimumMeters,
                                      paceMinSecPerKm: nil, paceMaxSecPerKm: nil,
                                      adjustment: .minimumByChoice, planWorkout: day.planWorkout, strength: nil)
                day.durationSeconds = MinimumDay.seconds
                day.isDone = MinimumDay.isMet(bySeconds: longestRunTodaySeconds)
                return day
            }
            day.canBeMinimum = readiness != .red && longestRunTodayMeters == 0
                && (day.durationSeconds.map { $0 > MinimumDay.seconds } ?? ((day.distanceMeters ?? 0) > minimumMeters))
        }
        day.isDone = day.doneSeconds.map { longestRunTodaySeconds >= $0 } ?? day.isMet(byRunMeters: longestRunTodayMeters)
        return day
    }

    /// The longest run by time that started on `now`'s day, in seconds.
    public static func longestRunSeconds(on now: Date, in runs: [RunRecord], calendar: Calendar = .current) -> Double {
        runs.filter { calendar.isDate($0.startDate, inSameDayAs: now) }.map(\.durationSeconds).max() ?? 0
    }

    /// The longest run that started on `now`'s day.
    public static func longestRun(on now: Date, in runs: [RunRecord], calendar: Calendar = .current) -> Double {
        runs.filter { calendar.isDate($0.startDate, inSameDayAs: now) }.map(\.distanceMeters).max() ?? 0
    }

    private static func fromPlan(_ workout: Workout, strength: StrengthSession?,
                                 readiness: ReadinessLevel?,
                                 easyPace: ClosedRange<Double>?) -> DayPrescription {
        switch workout.kind {
        case .rest:
            return DayPrescription(kind: strength == nil ? .rest : .strength, source: .plan,
                                   workoutKind: nil, distanceMeters: nil,
                                   paceMinSecPerKm: nil, paceMaxSecPerKm: nil,
                                   adjustment: nil, planWorkout: workout, strength: strength)
        case .race:
            // Readiness never changes the race.
            return DayPrescription(kind: .race, source: .plan, workoutKind: .race,
                                   distanceMeters: workout.distanceMeters,
                                   paceMinSecPerKm: nil, paceMaxSecPerKm: nil,
                                   adjustment: nil, planWorkout: workout, strength: strength)
        default:
            break
        }

        if let session = workout.runWalk {
            let today = readiness == .red ? session.cut(to: redDistanceFactor) : session
            var day = DayPrescription(kind: .run, source: .plan, workoutKind: workout.kind,
                                      distanceMeters: today.estimatedMeters,
                                      paceMinSecPerKm: nil, paceMaxSecPerKm: nil,
                                      adjustment: today == session ? nil : .cutForRed,
                                      planWorkout: workout, strength: strength)
            day.durationSeconds = Double(today.totalSeconds)
            day.runWalk = today
            return day
        }

        let asWritten = DayPrescription(
            kind: .run, source: .plan, workoutKind: workout.kind,
            distanceMeters: workout.distanceMeters,
            paceMinSecPerKm: workout.paceMinSecPerKm > 0 ? workout.paceMinSecPerKm : nil,
            paceMaxSecPerKm: workout.paceMaxSecPerKm > 0 ? workout.paceMaxSecPerKm : nil,
            adjustment: nil, planWorkout: workout, strength: strength)

        switch readiness {
        case .red:
            // Rounded down to the tenth of a km the plan shows, so the
            // shown distance stays within the cut.
            let cut = (workout.distanceMeters * redDistanceFactor / 100).rounded(.down) * 100
            return eased(workout, to: cut, adjustment: .cutForRed, strength: strength, easyPace: easyPace)
        case .yellow where workout.kind.isQuality:
            return eased(workout, to: workout.distanceMeters, adjustment: .easedForYellow,
                         strength: strength, easyPace: easyPace)
        default:
            // Green, unknown, or yellow on a run that's already easy.
            return asWritten
        }
    }

    private static func eased(_ workout: Workout, to meters: Double, adjustment: Adjustment,
                              strength: StrengthSession?,
                              easyPace: ClosedRange<Double>?) -> DayPrescription {
        DayPrescription(kind: .run, source: .plan, workoutKind: .easy,
                        distanceMeters: meters,
                        paceMinSecPerKm: easyPace?.lowerBound, paceMaxSecPerKm: easyPace?.upperBound,
                        adjustment: adjustment, planWorkout: workout, strength: strength)
    }

    /// The plan's easy pace band in the week of `today`, else in its first
    /// week with an easy run. Nil when the plan has none.
    public static func easyPaceBand(in plan: TrainingPlan, today: Date = Date()) -> ClosedRange<Double>? {
        let weeks: [TrainingWeek]
        if let index = plan.currentWeekIndex(today: today), plan.weeks.indices.contains(index) {
            weeks = [plan.weeks[index]] + plan.weeks
        } else {
            weeks = plan.weeks
        }
        for week in weeks {
            if let easy = week.days.map(\.workout).first(where: {
                $0.kind == .easy && $0.paceMinSecPerKm > 0 && $0.paceMaxSecPerKm >= $0.paceMinSecPerKm
            }) {
                return easy.paceMinSecPerKm...easy.paceMaxSecPerKm
            }
        }
        return nil
    }
}
