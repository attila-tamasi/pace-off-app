// TrainingBreak.swift
// A week or more without a run, and what Pace Off says about it. After a
// break the recovery signals look good (the runner is rested), so without
// this the app would call a runner who stopped weeks ago "Ready" and leave
// it there. Pure and Sendable: Today, the voice line, the pushes and the
// VO₂ max screen read the same value.
//
// The fitness figures are from trained people who stopped: VO₂ max fell 7%
// in 21 days and settled 16% down after 56. Coyle et al., J Appl Physiol
// 1984, doi:10.1152/jappl.1984.57.6.1857.

import Foundation

public struct TrainingBreak: Equatable, Sendable {

    /// Calendar days since the last run.
    public let days: Int

    /// From here on the app speaks up.
    public static let minDays = 7
    /// From here on the plan's run is cut to the restart distance.
    public static let easePlanFromDays = 14
    /// `PushTargetEngine` reports this when no run is known at all.
    static let unknownDays = 999

    /// Nil under a week, and when no run is known.
    public init?(days: Int?) {
        guard let days, days >= Self.minDays, days < Self.unknownDays else { return nil }
        self.days = days
    }

    /// Days from the last run before today to today, today's own runs left
    /// out. `lastRunBeforeToday` stands in when `runs` (90 days) holds none.
    /// Nil when no earlier run is known.
    public static func daysOff(runs: [RunRecord], lastRunBeforeToday: Date?, today: Date,
                               calendar: Calendar = .current) -> Int? {
        let startOfToday = calendar.startOfDay(for: today)
        let inWindow = runs.map(\.startDate).filter { $0 < startOfToday }.max()
        guard let last = inWindow ?? lastRunBeforeToday, last < startOfToday else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: startOfToday).day
    }

    // MARK: - Copy

    public var headline: String { String(localized: "\(days) days without a run") }

    public var message: String {
        switch days {
        case ..<21:
            String(localized: "Fitness fades within weeks of stopping. One easy run today stops the slide.")
        case ..<56:
            String(localized: "When trained people stopped, their VO₂ max fell about 7% in three weeks. It comes back, but only if you start.")
        default:
            String(localized: "When trained people stopped, their VO₂ max was down about 16% after eight weeks. Start small: a run with walk breaks counts.")
        }
    }

    /// Replaces "you're clear to push" on a green day: after a break, green
    /// only means rested.
    public var restedNote: String {
        String(localized: "You're rested. Recovery isn't what's missing now, running is.")
    }

    /// The Today card's line, a different one each day.
    func cardLine(distance: String) -> String {
        switch days % 3 {
        case 0: String(localized: "\(days) days without a run. Fitness is fading. \(distance) easy today.")
        case 1: String(localized: "\(days) days of rest is plenty. \(distance) easy gets you back.")
        default: String(localized: "Day \(days) without a run. End it today: \(distance), easy.")
        }
    }

    /// The push's line, a different one each day.
    func pushLine(distance: String) -> String {
        switch days % 3 {
        case 0: String(localized: "\(days) days without running. \(distance) today.")
        case 1: String(localized: "\(days) days off. Enough rest. \(distance).")
        default: String(localized: "Fitness is fading. \(distance) easy today.")
        }
    }

    /// The nudges sent this many days after the last run, for a runner who
    /// stopped opening the app: iOS then stops refreshing it too, so they're
    /// scheduled ahead and replaced on every refresh.
    static func awayBody(days: Int) -> String {
        switch days {
        case ..<14: String(localized: "A week without a run. One easy run today keeps your fitness.")
        case ..<21: String(localized: "Two weeks without a run. Fitness is starting to go. Run easy today.")
        case ..<30: String(localized: "Three weeks without a run. Your VO₂ max is paying for it. 20 easy minutes today.")
        case ..<60: String(localized: "A month without a run. Start small: 20 minutes, walk breaks allowed.")
        default: String(localized: "Two months without a run. It's not too late. Open Pace Off for a short first one.")
        }
    }
}
