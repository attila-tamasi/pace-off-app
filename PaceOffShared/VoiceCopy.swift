// VoiceCopy.swift
// Drill-sergeant voice library — PRD §8.2.
// One state, one line. No randomization in MVP.

import Foundation

public enum VoiceState: Sendable, Equatable {
    case streakDay1(yesterdayKm: Double, todayKm: Double)
    case streakDay7Plus(streakDays: Int)
    case onTrack(todayKm: Double)
    case skipOneDay(todayKm: Double)
    case skipTwoDays(todayKm: Double)
    case skipThreePlusDays(todayKm: Double)
    /// A week or more without a run (`TrainingBreak`).
    case longBreak(TrainingBreak, todayKm: Double)
    /// The same on a plan rest day.
    case longBreakPlanRest(TrainingBreak)
    case vo2MaxDeclining(deltaPerMonth: Double, todayKm: Double)
    case recovery(todayKm: Double)
    case ranToday(streakDays: Int)
    case planStillToDo
    case runCompletedHitTarget(tomorrowKm: Double)
    case runCompletedShortfall(actualKm: Double, targetKm: Double)
    case fatigueGuard
    /// A plan rest day, with the strength session's summary when it has one.
    case planRestDay(strength: String?)
    case raceDay(km: Double)
    /// The runner said they're unwell: rest, whatever the plan said.
    case unwellRest
    /// A run and walk session, by time: "6 × 90 s run, 2 min walk".
    case runWalk(String)
    /// The runner chose ten easy minutes (`MinimumDay`).
    case minimumDay
    /// And ran them.
    case minimumDone

    /// `target.daysSinceLastRun` counts calendar days back to the last run:
    /// 0 means the runner already ran today, 1 that the last run was
    /// yesterday, so nothing was skipped. Only from 2 on was a day missed,
    /// and the skip count is one less than the gap.
    ///
    /// `currentStreak` is `RunStreak.current`: it includes today once
    /// today has a run, and runs through yesterday until then.
    ///
    /// `planStatus` is today's plan status, if a plan is active. A run today
    /// that falls short of the plan's workout doesn't close the day, and
    /// planned rest since the last run is no skip.
    ///
    /// `prescription` is the day's one prescription (`DayPrescription`).
    /// With one from the plan, its distance is the one the line names, a
    /// plan rest day gets rest copy and a race day race copy.
    public init(target: RunTarget,
                yesterday: RunRecord?,
                currentStreak: Int,
                planStatus: PlanDayStatus? = nil,
                prescription: DayPrescription? = nil) {
        if prescription?.adjustment == .restForUnwell {
            self = .unwellRest
            return
        }
        if let prescription, prescription.adjustment == .minimumByChoice {
            self = prescription.isDone ? .minimumDone : .minimumDay
            return
        }
        let planDay = prescription?.source == .plan ? prescription : nil
        // The distance Today's hero shows: the prescription's (the plan's
        // run, or the target in the runner's whole units), else the
        // *displayed* (rounded-up) target, so the line matches the hero.
        let displayedKm = prescription?.distanceKm ?? Double(target.displayedDistanceKm)
        let gap = target.daysSinceLastRun

        // Today's run is in: nothing left to push for, unless it fell short
        // of the plan's workout.
        if gap == 0 {
            if let planDay, planDay.kind == .run {
                self = planDay.isDone ? .ranToday(streakDays: currentStreak) : .planStillToDo
            } else if planDay == nil, let planStatus, planStatus.workout != nil,
                      !planStatus.isRestDay, !planStatus.isCompleted {
                self = .planStillToDo
            } else {
                self = .ranToday(streakDays: currentStreak)
            }
            return
        }
        let trainingBreak = TrainingBreak(days: gap)
        if planDay?.kind == .rest, let trainingBreak {
            self = .longBreakPlanRest(trainingBreak)
            return
        }
        switch planDay?.kind {
        case .rest?, .strength?:
            self = .planRestDay(strength: planDay?.strength?.summary)
            return
        case .race?:
            self = .raceDay(km: displayedKm)
            return
        default:
            break
        }
        if let session = planDay?.runWalk {
            self = .runWalk(session.structure)
            return
        }
        // The engine's tone decides the restart and recovery days; the copy
        // follows it, so the words never fight the badge next to them.
        if let trainingBreak {
            self = .longBreak(trainingBreak, todayKm: displayedKm)
            return
        }
        let onSchedule = planDay != nil && planStatus?.onlyRestSinceLastRun == true
        if target.tone == .restart, !onSchedule {
            self = .skipThreePlusDays(todayKm: displayedKm)
            return
        }
        if target.tone == .recovery {
            self = .recovery(todayKm: displayedKm)
            return
        }
        if target.fatigueGuardActive {
            self = .fatigueGuard
            return
        }
        if onSchedule {
            self = .onTrack(todayKm: displayedKm)
            return
        }
        switch gap {
        case 1:
            // The engine sets a slope only for a trend beyond noise, so any
            // falling one is a real decline.
            if let slope = target.vo2MaxSlope, slope < 0 {
                // VO2Max declining wins over a neutral streak line.
                self = .vo2MaxDeclining(deltaPerMonth: abs(slope) * 4.0, todayKm: displayedKm)
            } else if currentStreak >= 7 {
                // The streak runs through yesterday; today's run makes it one longer.
                self = .streakDay7Plus(streakDays: currentStreak + 1)
            } else if let y = yesterday {
                self = .streakDay1(yesterdayKm: y.distanceKm, todayKm: displayedKm)
            } else {
                self = .onTrack(todayKm: displayedKm)
            }
        case 2:
            self = .skipOneDay(todayKm: displayedKm)
        case 3:
            self = .skipTwoDays(todayKm: displayedKm)
        default:
            self = .skipThreePlusDays(todayKm: displayedKm)
        }
    }
}

public struct VoiceCopy: Sendable {

    /// Distances are said in this unit; the states carry kilometres.
    public let units: UnitFormatter

    public init(units: UnitFormatter = .metric) {
        self.units = units
    }

    /// Notification body — max ~8 words per PRD §8.1.
    public func notification(for state: VoiceState) -> String {
        switch state {
        case .streakDay1(_, let today):
            return String(localized: "Yesterday: done. Today: \(format(today)) \(units.unit.symbol).")
        case .streakDay7Plus(let days):
            return String(localized: "Day \(days). Don't waste it.")
        case .onTrack(let today):
            return String(localized: "On track. \(format(today)) \(units.unit.symbol) today.")
        case .skipOneDay(let today):
            return String(localized: "You skipped yesterday. Run \(format(today)) \(units.unit.symbol).")
        case .skipTwoDays(_):
            return String(localized: "Two days. This is the run.")
        case .skipThreePlusDays(let today):
            return String(localized: "Restart. \(format(today)) \(units.unit.symbol). Now.")
        case .longBreak(let trainingBreak, let today):
            return trainingBreak.pushLine(distance: "\(format(today)) \(units.unit.symbol)")
        case .longBreakPlanRest(let trainingBreak):
            return String(localized: "\(trainingBreak.days) days without running. Plan rests today.")
        case .vo2MaxDeclining(_, let today):
            return String(localized: "Fitness dropped. \(format(today)) \(units.unit.symbol) today.")
        case .recovery(let today):
            return String(localized: "Recovery day. Easy \(format(today)) \(units.unit.symbol), nothing more.")
        case .ranToday:
            return String(localized: "Run logged. Recover and go again tomorrow.")
        case .planStillToDo:
            return String(localized: "Run logged. The plan's workout is still on.")
        case .runCompletedHitTarget:
            return String(localized: "Done.")
        case .runCompletedShortfall:
            return String(localized: "Short. Tomorrow we close it.")
        case .fatigueGuard:
            return String(localized: "HR is up. Easy run today.")
        case .planRestDay(let strength):
            return strength.map { String(localized: "Strength day: \($0). No run today.") } ?? String(localized: "Rest day. Recovery is training too.")
        case .raceDay(let km):
            return String(localized: "Race day. \(format(km)) \(units.unit.symbol). Start controlled.")
        case .unwellRest:
            return String(localized: "You said you're unwell. Rest today: getting well comes first.")
        case .runWalk(let structure):
            return String(localized: "\(structure). Slow enough to talk.")
        case .minimumDay:
            return String(localized: "\(MinimumDay.minutes) easy minutes. Just get out the door.")
        case .minimumDone:
            return String(localized: "You went anyway. That counts.")
        }
    }

    /// Today card — max ~12 words per PRD §8.1.
    public func todayCard(for state: VoiceState) -> String {
        switch state {
        case .streakDay1(let y, let t):
            return String(localized: "Yesterday was \(format(y)). Today is \(format(t)). Earn the streak.")
        case .streakDay7Plus(let days):
            return String(localized: "\(days) days. The streak is the product. Protect it.")
        case .onTrack(let t):
            return String(localized: "On track. Keep it rolling. Today: \(format(t)) \(units.unit.symbol).")
        case .skipOneDay(let t):
            return String(localized: "One skip. Two becomes a habit. Today: \(format(t)) \(units.unit.symbol).")
        case .skipTwoDays(let t):
            return String(localized: "Two skips. Today is mandatory. Target: \(format(t)) \(units.unit.symbol).")
        case .skipThreePlusDays(let t):
            return String(localized: "Restart day. Don't argue. \(format(t)) \(units.unit.symbol). Lace up.")
        case .longBreak(let trainingBreak, let t):
            return trainingBreak.cardLine(distance: "\(format(t)) \(units.unit.symbol)")
        case .longBreakPlanRest(let trainingBreak):
            return String(localized: "\(trainingBreak.days) days without a run. Plan rests today. Don't skip the next.")
        case .vo2MaxDeclining(let d, let t):
            return String(localized: "VO2Max down \(formatDecimal(d, places: 1)) this month. Fix it. \(format(t)) \(units.unit.symbol).")
        case .recovery(let t):
            return String(localized: "Recovery day. \(format(t)) \(units.unit.symbol), easy pace. Rest is part of training.")
        case .ranToday(let days):
            return days >= 2
                ? String(localized: "Run logged. \(days) days straight. Recover and go again tomorrow.")
                : String(localized: "Run logged. Recover and go again tomorrow.")
        case .planStillToDo:
            return String(localized: "Run logged, but today's plan workout is still to do.")
        case .runCompletedHitTarget(let tomorrow):
            return String(localized: "Done. Tomorrow: \(format(tomorrow)) \(units.unit.symbol).")
        case .runCompletedShortfall(let actual, let target):
            return String(localized: "Finished \(format(actual)) of \(format(target)). Tomorrow we close the gap.")
        case .fatigueGuard:
            return String(localized: "Resting HR is elevated. Easy run today, no hero stuff.")
        case .planRestDay(let strength):
            return strength.map { String(localized: "Strength day on your plan: \($0). No run today.") }
                ?? String(localized: "Rest day on your plan. Recovery is training too.")
        case .raceDay(let km):
            return String(localized: "Race day: \(format(km)) \(units.unit.symbol). Start controlled and let the taper work.")
        case .unwellRest:
            return String(localized: "You said you're unwell, so no run today. Rest and get well.")
        case .runWalk(let structure):
            return String(localized: "\(structure). Go slow enough to talk. The walks are part of it.")
        case .minimumDay:
            return String(localized: "\(MinimumDay.minutes) easy minutes. Getting out the door is the whole job.")
        case .minimumDone:
            return String(localized: "You didn't feel like it and went anyway. Today counts.")
        }
    }

    /// Format kilometers as either a whole number (`"8"`) when the value is
    /// integral or one decimal place (`"5.4"`) otherwise. Targets are always
    /// integral after rounding-up; actual run distances keep their decimal.
    private func format(_ km: Double) -> String {
        units.number(km * 1000)
    }
    private func formatDecimal(_ v: Double, places: Int) -> String {
        v.formatted(.number.precision(.fractionLength(places)).locale(units.locale).grouping(.never))
    }
}
