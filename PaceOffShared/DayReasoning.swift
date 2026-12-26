// DayReasoning.swift
// Why today's run is what it is: every signal that moved the prescription,
// strongest first, each with its number, then where the run comes from.
// Today shows the list, and the morning push leads with the strongest one.
// Reads what the engines decided and decides nothing. Pure and Sendable.

import Foundation

public struct DayReason: Sendable, Equatable, Identifiable {

    public enum Kind: String, Sendable {
        case unwell, minimum, trainingBreak, readiness, restingHR, longRunYesterday, cap, heat
        /// The daily target went up for days off or a falling VO₂ max.
        case push
        /// Where the run comes from: the plan's week, or the usual run.
        case source
        /// Recovery is on baseline and changed nothing.
        case recovered
    }

    public let kind: Kind
    /// With its number: "HRV 44 ms, usually 63. That cut today's run."
    public let text: String
    /// For a push, without the body's numbers, which others can read on a
    /// Lock Screen: "HRV is low, so today is cut short." Nil when the push
    /// says it already, or it didn't change the day.
    public let pushText: String?

    public var id: Kind { kind }

    init(_ kind: Kind, _ text: String, push: String? = nil) {
        self.kind = kind
        self.text = text
        pushText = push
    }

    /// Whether it changed the day, rather than explaining where it starts.
    public var isChange: Bool { kind != .source && kind != .recovered }
}

public enum DayReasoning {

    /// - Parameters:
    ///   - target: the daily target; its reasons count only on a day
    ///     without a plan workout.
    ///   - yesterdayMeters: yesterday's longest run, 0 without one.
    ///   - daysOff: `TrainingBreak.daysOff`, today's runs left out.
    public static func reasons(for day: DayPrescription,
                               readiness: DailyReadiness?,
                               target: RunTarget?,
                               plan: TrainingPlan?,
                               yesterdayMeters: Double = 0,
                               daysOff: Int? = nil,
                               now: Date,
                               units: UnitFormatter) -> [DayReason] {
        var reasons: [DayReason] = []
        let onTarget = day.source == .dailyTarget

        if day.adjustment == .restForUnwell {
            reasons.append(DayReason(.unwell, String(localized: "You said you're unwell, so today is rest.")))
        }
        if day.adjustment == .minimumByChoice {
            reasons.append(DayReason(.minimum, String(localized: "You chose \(MinimumDay.minutes) easy minutes today, and they count.")))
        }
        let asksForRun = day.kind == .run && day.adjustment != .minimumByChoice
        if asksForRun {
            if let off = daysOff, let trainingBreak = TrainingBreak(days: off),
               onTarget ? target?.tone == .restart : day.adjustment == .easedAfterBreak {
                reasons.append(DayReason(.trainingBreak,
                    String(localized: "\(trainingBreak.headline), so today restarts short and easy.")))
            } else if onTarget, let target, target.tone == .restart {
                reasons.append(DayReason(.trainingBreak,
                    String(localized: "\(target.daysSinceLastRun) days since your last run, so today restarts easy.")))
            }
            if let reason = readinessReason(day, readiness: readiness, target: target) { reasons.append(reason) }
            if onTarget, let target {
                if target.tone == .recovery, readiness?.level != .red, yesterdayMeters > 0 {
                    reasons.append(DayReason(.longRunYesterday,
                        String(localized: "Yesterday was long at \(units.distance(yesterdayMeters)), so today is short."),
                        push: String(localized: "Yesterday was long, so today is short.")))
                }
                if target.fatigueGuardActive {
                    reasons.append(DayReason(.restingHR,
                        String(localized: "Resting heart rate is up on this week's average, so today doesn't go past your usual run."),
                        push: String(localized: "Resting heart rate is up, so today stays at your usual.")))
                }
            }
            if let note = day.capNote(in: units) {
                reasons.append(DayReason(.cap, "\(note)."))
            }
            if let heat = day.heat {
                reasons.append(DayReason(.heat, "\(heat.note())."))
            }
            // Only a target that did end up above the usual run was pushed.
            if onTarget, let target, target.distanceMeters > target.baselineMeters, target.tone != .restart {
                if target.vo2MaxSlope.map({ $0 < 0 }) == true {
                    reasons.append(DayReason(.push,
                        String(localized: "Your VO₂ max is falling, so today asks for more than your usual run."),
                        push: String(localized: "Your VO₂ max is falling, so today asks for more.")))
                } else if target.daysSinceLastRun == 2 {
                    reasons.append(DayReason(.push,
                        String(localized: "No run yesterday, so today asks for a little more than your usual run.")))
                } else {
                    reasons.append(DayReason(.push,
                        String(localized: "A little more than your usual run, to keep you moving forward.")))
                }
            }
        }
        let isOrdinary = reasons.isEmpty
        reasons.append(contentsOf: source(day, target: target, plan: plan, now: now, units: units))
        if asksForRun, isOrdinary, readiness?.level == .green {
            reasons.append(DayReason(.recovered, String(localized: "Recovery is on baseline, so nothing holds today back.")))
        }
        return reasons
    }

    /// The line the morning push leads with: the strongest reason that has
    /// one. Nil on an ordinary day.
    public static func pushLead(_ reasons: [DayReason]) -> DayReason? {
        guard let strongest = reasons.first, strongest.pushText != nil else { return nil }
        return strongest
    }

    // MARK: - Pieces

    private static func readinessReason(_ day: DayPrescription, readiness: DailyReadiness?,
                                        target: RunTarget?) -> DayReason? {
        guard let readiness, readiness.level != .green else { return nil }
        let isRed = readiness.level == .red
        switch day.source {
        case .plan: guard day.adjustment == .cutForRed || day.adjustment == .easedForYellow else { return nil }
        case .dailyTarget: guard target?.readinessCapApplied == true || isRed else { return nil }
        }
        let signals = signals(readiness)
        let effect = isRed ? String(localized: "so today is cut short and easy.")
            : day.adjustment == .easedForYellow
                ? String(localized: "so today's \(day.planWorkout?.kind.displayName.lowercased() ?? String(localized: "session")) runs easy.")
                : String(localized: "so today doesn't go past your usual run.")
        guard !signals.isEmpty else {
            let plain = isRed ? String(localized: "Readiness is red") : String(localized: "Readiness is yellow")
            return DayReason(.readiness, "\(plain), \(effect)", push: "\(plain), \(effect)")
        }
        return DayReason(.readiness, "\(signals.map(\.full).joined(separator: " · ")), \(effect)",
                         push: "\(signals[0].short), \(effect)")
    }

    /// The signals that are off, the furthest from usual first, graded with
    /// the engine's own thresholds.
    private static func signals(_ readiness: DailyReadiness) -> [(full: String, short: String)] {
        var found: [(severity: Double, full: String, short: String)] = []
        if let hrv = readiness.hrvMs, let usual = readiness.hrvBaselineMs, usual > 0 {
            let drop = 1 - hrv / usual
            if drop >= ReadinessEngine.hrvYellowDrop {
                found.append((drop / ReadinessEngine.hrvYellowDrop,
                              String(localized: "HRV \(Int(hrv.rounded())) ms, usually \(Int(usual.rounded()))"),
                              String(localized: "HRV is low")))
            }
        }
        if let bpm = readiness.restingHR, let usual = readiness.restingHRBaseline, usual > 0 {
            let rise = bpm / usual - 1
            if rise >= ReadinessEngine.rhrYellowRise {
                found.append((rise / ReadinessEngine.rhrYellowRise,
                              String(localized: "Resting heart rate \(Int(bpm.rounded())) bpm, usually \(Int(usual.rounded()))"),
                              String(localized: "Resting heart rate is up")))
            }
        }
        if let hours = readiness.sleepHours, let usual = readiness.sleepBaselineHours, usual > 0 {
            let short = 1 - hours / usual
            if short >= ReadinessEngine.sleepYellowShort {
                found.append((short / ReadinessEngine.sleepYellowShort,
                              String(localized: "Slept \(ReadinessEngine.sleepText(hours: hours)), usually \(ReadinessEngine.sleepText(hours: usual))"),
                              String(localized: "You slept little")))
            }
        }
        if let feeling = readiness.feeling, feeling.severity >= 1 {
            let said = String(localized: "You feel \(feeling.displayName.lowercased())")
            found.append((1, said, said))
        }
        return found.sorted { $0.severity > $1.severity }.map { ($0.full, $0.short) }
    }

    private static func source(_ day: DayPrescription, target: RunTarget?, plan: TrainingPlan?, now: Date,
                               units: UnitFormatter) -> [DayReason] {
        guard day.source == .plan, let workout = day.planWorkout else {
            guard let target, target.tone != .restart else { return [] }
            return [DayReason(.source,
                String(localized: "Your usual run of the last 14 days is \(units.distance(target.baselineMeters)). Each day's target starts from there."))]
        }
        let what = switch workout.kind {
        case .rest: day.strength == nil && day.adjustment != .restForUnwell
            ? String(localized: "a rest day, so the last sessions can sink in")
            : String(localized: "no run")
        case .race: String(localized: "your race")
        default: "\(workout.kind.displayName.lowercased()), \(workout.summary(in: units))"
        }
        guard let plan, let week = plan.currentWeekIndex(today: now) else {
            return [DayReason(.source, String(localized: "Your plan has \(what)."))]
        }
        return [DayReason(.source, String(localized: "Week \(week + 1) of \(plan.weekCount) in your plan: \(what)."))]
    }
}

extension DayPrescription {

    /// What today asked for before today's runs: the daily target follows
    /// every run in Health, so once there's one today, the target it was
    /// run against has to be worked out without it.
    public static func beforeTodaysRuns(snapshot: HealthDataSnapshot, planStatus: PlanDayStatus?,
                                        plan: TrainingPlan?, readiness: DailyReadiness?,
                                        heat: HeatEasing?, minimumChosen: Bool, hasRunBefore: Bool,
                                        units: UnitFormatter, now: Date,
                                        calendar: Calendar = .current) -> DayPrescription? {
        let startOfToday = calendar.startOfDay(for: now)
        let runs = snapshot.runs.filter { $0.startDate < startOfToday }
        let target = PushTargetEngine().target(PushTargetEngine.Inputs(
            today: now, runs: runs, vo2Max: snapshot.vo2Max.filter { $0.date < startOfToday },
            restingHeartRate: snapshot.restingHR, readiness: readiness?.level,
            lastRunBeforeToday: snapshot.lastRunBeforeToday), hasRunBefore: hasRunBefore)
        return make(planStatus: planStatus, readiness: readiness?.level, target: target,
                    easyPace: plan.flatMap { easyPaceBand(in: $0, today: now) },
                    singleRunCapMeters: SingleRunCap.capMeters(runs: runs, today: now, calendar: calendar),
                    unwell: readiness?.feeling == .unwell,
                    daysOff: TrainingBreak.daysOff(runs: runs, lastRunBeforeToday: snapshot.lastRunBeforeToday,
                                                   today: now, calendar: calendar),
                    minimumChosen: minimumChosen, units: units)?.eased(by: heat)
    }
}
