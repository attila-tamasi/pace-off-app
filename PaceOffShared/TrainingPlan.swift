// TrainingPlan.swift
// Value types for a multi-week training plan. Codable so the active plan can
// be persisted to the App Group container the same way HealthDataSnapshot is.

import Foundation

// MARK: - Difficulty tier

/// What "Easy / Medium / Aggressive" means in practice. These tiers drive:
/// - Number of runs per week
/// - Whether quality (tempo / interval) sessions are included
/// - Weekly mileage curve
/// - How aggressive the long-run buildup is
public enum PlanTier: String, Codable, Sendable, CaseIterable, Identifiable {
    case easy
    case medium
    case aggressive

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .easy:       return "Easy"
        case .medium:     return "Medium"
        case .aggressive: return "Aggressive"
        }
    }

    public var runsPerWeek: Int {
        switch self {
        case .easy:       return 3
        case .medium:     return 4
        case .aggressive: return 5
        }
    }

    public var blurb: String {
        switch self {
        case .easy:
            return "Three runs a week: one long, two easy. For building a base or coming back from time off."
        case .medium:
            return "Four runs a week: long run, one quality session (tempo or intervals), two easies."
        case .aggressive:
            return "Five runs a week: long run, two quality sessions, recovery easies. For experienced runners chasing a PB."
        }
    }
}

// MARK: - Day-of-week

/// Mon..Sun. We avoid Foundation's `Calendar.Weekday` because its raw values
/// are calendar-dependent (Sunday = 1 in Gregorian, but plans want a stable
/// Mon-first ordering for display).
public enum Weekday: Int, Codable, Sendable, CaseIterable, Identifiable {
    case monday = 0, tuesday, wednesday, thursday, friday, saturday, sunday

    public var id: Int { rawValue }

    /// The weekday `date` falls on. Calendar.weekday returns 1 = Sunday …
    /// 7 = Saturday on Gregorian; ours runs Monday = 0 … Sunday = 6.
    public init(date: Date, calendar: Calendar = .current) {
        self = Weekday(rawValue: (calendar.component(.weekday, from: date) + 5) % 7) ?? .monday
    }

    public var shortName: String {
        switch self {
        case .monday:    return "Mon"
        case .tuesday:   return "Tue"
        case .wednesday: return "Wed"
        case .thursday:  return "Thu"
        case .friday:    return "Fri"
        case .saturday:  return "Sat"
        case .sunday:    return "Sun"
        }
    }

    public var displayName: String {
        switch self {
        case .monday:    return "Monday"
        case .tuesday:   return "Tuesday"
        case .wednesday: return "Wednesday"
        case .thursday:  return "Thursday"
        case .friday:    return "Friday"
        case .saturday:  return "Saturday"
        case .sunday:    return "Sunday"
        }
    }
}

// MARK: - Workout kind

public enum WorkoutKind: String, Codable, Sendable, CaseIterable {
    case easy         // E pace — most of the volume
    case long         // E pace, but the week's longest distance
    case marathonPace // M pace — race-specific endurance for HM / marathon goals
    case tempo        // around T pace, continuous (15–30 min sustained)
    case threshold    // T pace, often as cruise intervals (e.g. 4 × 1 km @ T)
    case interval     // I pace (95–100% VO2max) reps with jog recovery
    case strides      // short fast accelerations (~20 s × 4–6), no full quality session
    case rest         // explicit rest day, kept for display
    case race         // the goal race itself, on the race date
    case runWalk      // timed runs with walk breaks (`RunWalkSession`), no pace

    public var displayName: String {
        switch self {
        case .easy:         return "Easy"
        case .long:         return "Long"
        case .marathonPace: return "Marathon Pace"
        case .tempo:        return "Tempo"
        case .threshold:    return "Threshold"
        case .interval:     return "Interval"
        case .strides:      return "Strides"
        case .rest:         return "Rest"
        case .race:         return "Race day"
        case .runWalk:      return String(localized: "Run and walk")
        }
    }

    /// True for the harder workouts the plan should buffer with easy days.
    public var isQuality: Bool {
        switch self {
        case .tempo, .threshold, .interval, .marathonPace: return true
        default: return false
        }
    }

    /// The sessions the plan views mark: quality work, the long run and
    /// the race.
    public var isKeySession: Bool {
        isQuality || self == .long || self == .race
    }
}

// MARK: - Workout

/// A single prescribed workout for one day. Distances are in meters; paces
/// are seconds-per-kilometre. A pace `range` of single-value low==high means
/// "hit this pace exactly"; otherwise interpret as a band the runner should
/// stay within.
public struct Workout: Codable, Sendable, Equatable {
    public let kind: WorkoutKind
    /// Total distance, in meters. Includes warm-up + main + cool-down for
    /// interval sessions, so this is a "go for a run of about X km" number.
    public let distanceMeters: Double
    /// Pace target range (sec/km). Inclusive on both ends. For rest days
    /// `paceMinSecPerKm == paceMaxSecPerKm == 0` — treat as "n/a".
    public let paceMinSecPerKm: Double
    public let paceMaxSecPerKm: Double
    public let notes: String?
    /// The run and walk steps of a timed session. The distance is then an
    /// estimate and isn't shown. Nil for a run by distance.
    public let runWalk: RunWalkSession?

    public init(kind: WorkoutKind,
                distanceMeters: Double,
                paceMinSecPerKm: Double,
                paceMaxSecPerKm: Double,
                notes: String? = nil,
                runWalk: RunWalkSession? = nil) {
        self.kind = kind
        self.distanceMeters = distanceMeters
        self.paceMinSecPerKm = paceMinSecPerKm
        self.paceMaxSecPerKm = paceMaxSecPerKm
        self.notes = notes
        self.runWalk = runWalk
    }

    public var distanceKm: Double { distanceMeters / 1000 }

    /// A rest day.
    public static let rest = Workout(kind: .rest, distanceMeters: 0,
                                     paceMinSecPerKm: 0, paceMaxSecPerKm: 0)

    /// The summary on one line that also names the day: "Race day · 21.1 km"
    /// on the race, the plain summary otherwise. For notifications and the
    /// widget, which show no workout-kind label next to it.
    public var headline: String { headline(in: .metric) }

    /// `headline` in the runner's unit.
    public func headline(in units: UnitFormatter) -> String {
        kind == .race ? "Race day · \(summary(in: units))" : summary(in: units)
    }

    /// "12.0 km · 5:25–5:45/km" / "Rest" / "Strides".
    public var summary: String { summary(in: .metric) }

    /// `summary` in the runner's unit: "7.5 mi · 8:43–9:15/mi".
    public func summary(in units: UnitFormatter) -> String {
        if kind == .rest { return "Rest" }
        if let runWalk { return runWalk.summary }
        let distance = units.distanceOneDecimal(distanceMeters)
        if paceMinSecPerKm <= 0 { return distance }
        return "\(distance) · \(formattedPaceRange(in: units))"
    }

    public var formattedPaceRange: String { formattedPaceRange(in: .metric) }

    /// `notes` in the runner's unit (`UnitFormatter.sessionNotes`). A saved
    /// plan can hold notes written with an em dash, which copy no longer uses.
    public func notes(in units: UnitFormatter) -> String? {
        notes.map { units.sessionNotes($0.replacingOccurrences(of: " \u{2014} ", with: ": ")) }
    }

    public func formattedPaceRange(in units: UnitFormatter) -> String {
        guard paceMinSecPerKm > 0 else { return "" }
        return units.paceBand(minSecondsPerKm: paceMinSecPerKm, maxSecondsPerKm: paceMaxSecPerKm)
    }
}

// MARK: - Strength

/// The kit a plan's strength sessions use. A plan without strength work
/// has none (`TrainingPlan.crossTraining` is nil).
public enum StrengthEquipment: String, Codable, Sendable, CaseIterable, Identifiable {
    case kettlebell
    case freeWeights

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .kettlebell:  return "Kettlebell"
        case .freeWeights: return "Free weights"
        }
    }
}

/// A strength session: about half an hour of full-body, running-specific
/// work, on a day of its own or after an easy run.
public struct StrengthSession: Codable, Sendable, Equatable {
    public let equipment: StrengthEquipment
    public let minutes: Int
    /// "Swings 3×15 · goblet squats 3×10 · …"
    public let notes: String

    public init(equipment: StrengthEquipment, minutes: Int, notes: String) {
        self.equipment = equipment
        self.minutes = minutes
        self.notes = notes
    }

    /// "Kettlebell · 35 min".
    public var summary: String { "\(equipment.displayName) · \(minutes) min" }
}

// MARK: - Training day & week

public struct TrainingDay: Codable, Sendable, Equatable, Identifiable {
    public let weekday: Weekday
    /// The day's run; `.rest` when there's none.
    public let workout: Workout
    /// The day's strength session, if any. It rides alongside the run, so
    /// a strength-only day is still a rest day for running. Nil in plans
    /// saved before strength work existed.
    public let strength: StrengthSession?

    public var id: Int { weekday.rawValue }

    public init(weekday: Weekday, workout: Workout, strength: StrengthSession? = nil) {
        self.weekday = weekday
        self.workout = workout
        self.strength = strength
    }

    /// No run, but a strength session: a rest day for running.
    public var isStrengthOnly: Bool { workout.kind == .rest && strength != nil }
}

public struct TrainingWeek: Codable, Sendable, Equatable, Identifiable {
    /// 1-based week number (Week 1, Week 2, ...).
    public let index: Int
    /// Always 7 days, Mon..Sun, even on rest days.
    public let days: [TrainingDay]

    public var id: Int { index }

    public init(index: Int, days: [TrainingDay]) {
        self.index = index
        self.days = days
    }

    /// Sum of run distances this week, in meters.
    public var totalDistanceMeters: Double {
        days.reduce(0) { $0 + ($1.workout.kind == .rest ? 0 : $1.workout.distanceMeters) }
    }

    public var totalDistanceKm: Double { totalDistanceMeters / 1000 }

    /// Count of non-rest days.
    public var runCount: Int {
        days.reduce(0) { $0 + ($1.workout.kind == .rest ? 0 : 1) }
    }
}

// MARK: - Training plan

public struct TrainingPlan: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let goal: RunningGoal
    public let tier: PlanTier
    public let longRunDay: Weekday
    /// Mon..Sun weeks, in chronological order.
    public let weeks: [TrainingWeek]
    /// VDOT used to compute the paces — captured so the UI can explain *why*
    /// these paces and so we know when to suggest a recompute.
    public let vdot: Double
    /// True when the VDOT was a beginner-default fallback (no VO2 max, no
    /// PB to anchor on).
    public let usedBeginnerDefault: Bool
    /// When the plan was generated.
    public let createdAt: Date
    /// The day week 1 begins, when it isn't `createdAt`. A plan built for a
    /// race counts its weeks back from race day, so the race is the last
    /// day of the last week: week 1 can begin a few days before the plan
    /// was generated, or, for a race further out than the plan's length,
    /// weeks after it. Optional so plans saved before this field existed
    /// still decode.
    public let startDate: Date?
    /// The kit for the plan's strength sessions, or nil for a running-only
    /// plan. Optional so plans saved before strength work still decode.
    public let crossTraining: StrengthEquipment?
    /// Where the paces come from, for the plan detail. Nil for a plan saved
    /// before it was recorded.
    public let paceSource: PaceSource?
    /// Set on a run and walk plan (`RunWalkPlanner`): which week began on
    /// which day. Its weeks follow the sessions done, not the calendar.
    public let runWalk: RunWalkProgress?

    public init(id: UUID = UUID(),
                goal: RunningGoal,
                tier: PlanTier,
                longRunDay: Weekday,
                weeks: [TrainingWeek],
                vdot: Double,
                usedBeginnerDefault: Bool,
                createdAt: Date = Date(),
                startDate: Date? = nil,
                crossTraining: StrengthEquipment? = nil,
                paceSource: PaceSource? = nil,
                runWalk: RunWalkProgress? = nil) {
        self.id = id
        self.goal = goal
        self.tier = tier
        self.longRunDay = longRunDay
        self.weeks = weeks
        self.vdot = vdot
        self.usedBeginnerDefault = usedBeginnerDefault
        self.createdAt = createdAt
        self.startDate = startDate
        self.crossTraining = crossTraining
        self.paceSource = paceSource
        self.runWalk = runWalk
    }

    public var weekCount: Int { weeks.count }

    public var displayName: String {
        runWalk?.goal.displayName ?? "\(tier.displayName) \(goal.displayName) Plan"
    }

    /// The day week 1 begins.
    public var firstDay: Date {
        Calendar.current.startOfDay(for: startDate ?? createdAt)
    }

    /// The plan's last day: race day, for a plan built for one.
    public var lastDay: Date {
        Calendar.current.date(byAdding: .day, value: weeks.count * 7 - 1, to: firstDay) ?? firstDay
    }

    /// Its last day is behind us. A run and walk plan goes by sessions, not
    /// dates (`isRunWalkFinished`), so it never ends this way.
    public func hasEnded(today: Date = Date()) -> Bool {
        runWalk == nil && Calendar.current.startOfDay(for: today) > lastDay
    }

    /// The first day for display: "3 Mar", or "Tuesday, 3 March" with
    /// `long`. The year is added when it isn't `today`'s, so a start more
    /// than a year out can't pass for a nearer one.
    public func firstDayText(long: Bool = false, today: Date = Date()) -> String {
        let cal = Calendar.current
        var style = long
            ? Date.FormatStyle().weekday(.wide).day().month(.wide)
            : Date.FormatStyle().day().month(.abbreviated)
        if cal.component(.year, from: firstDay) != cal.component(.year, from: today) {
            style = style.year()
        }
        return firstDay.formatted(style)
    }

    /// True while the plan hasn't begun: it was built for a race further
    /// out than its length, so week 1 starts on a later day.
    public func startsLater(today: Date = Date()) -> Bool {
        firstDay > Calendar.current.startOfDay(for: today)
    }

    /// Which week index (0-based into `weeks`) does `today` fall into?
    /// Returns nil when `today` is before the plan starts or after it ends.
    public func currentWeekIndex(today: Date = Date()) -> Int? {
        if let runWalk {
            return runWalk.stage(on: today).flatMap { weeks.indices.contains($0.week) ? $0.week : nil }
        }
        let cal = Calendar.current
        let startOfPlan = firstDay
        let startOfToday = cal.startOfDay(for: today)
        guard let days = cal.dateComponents([.day], from: startOfPlan, to: startOfToday).day,
              days >= 0
        else { return nil }
        let weekIndex = days / 7
        return weekIndex < weeks.count ? weekIndex : nil
    }

    /// Number of weeks remaining (counts the current week as remaining):
    /// all of them before the plan starts, none after it ends.
    public func weeksRemaining(today: Date = Date()) -> Int {
        if startsLater(today: today) { return weeks.count }
        guard let idx = currentWeekIndex(today: today) else { return 0 }
        return weeks.count - idx
    }

    /// Today's prescribed workout, or nil when the plan isn't active today.
    public func todayWorkout(today: Date = Date()) -> Workout? {
        todayDay(today: today)?.workout
    }

    /// Today's whole day: its run and any strength session. Nil when the
    /// plan doesn't cover today.
    public func todayDay(today: Date = Date()) -> TrainingDay? {
        guard let weekIdx = currentWeekIndex(today: today) else { return nil }
        let weekday = Weekday(date: today)
        return weeks[weekIdx].days.first(where: { $0.weekday == weekday })
    }
}
