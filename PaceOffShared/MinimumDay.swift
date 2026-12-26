// MinimumDay.swift
// "Not feeling it today": the runner swaps the day's run for ten easy
// minutes, and the day still counts. A runner who doesn't feel like the
// whole run often runs nothing; this is the smaller thing to say yes to.
// The choice is kept in App Group defaults for today only, like `CheckIn`,
// and can be taken back. `DayPrescription` applies it, so Today, the
// pushes, the widget, Siri and the watch all follow. Pure but for the
// defaults it's stored in.

import Foundation

public enum MinimumDay {

    public static let minutes = 10
    public static var seconds: Double { Double(minutes * 60) }

    /// The share of the time that counts as done: a watch stopped a few
    /// seconds early doesn't take the day away.
    public static let completionFraction = 0.95

    /// The pace the distance is estimated at when the plan has no easy band.
    static let defaultSecondsPerKm = 420.0

    /// From this many short days in seven, Today says an easier plan may fit.
    public static let easierPlanFromDays = 3

    public static func isMet(bySeconds seconds: Double) -> Bool {
        seconds >= Self.seconds * completionFraction
    }

    /// Roughly how far the ten minutes go, in metres.
    static func estimatedMeters(easyPace: ClosedRange<Double>?) -> Double {
        let pace = easyPace.map { ($0.lowerBound + $0.upperBound) / 2 } ?? defaultSecondsPerKm
        return (seconds / max(pace, 1) * 1000).rounded()
    }

    // MARK: - Today's choice

    /// Whether the runner chose the minimum today.
    public static func isChosen(in defaults: UserDefaults?, now: Date = Date(),
                                calendar: Calendar = .current) -> Bool {
        guard let day = defaults?.object(forKey: AppGroup.Keys.minimumDay) as? Date else { return false }
        return calendar.isDate(day, inSameDayAs: now)
    }

    /// Chooses the minimum for today, or takes it back.
    public static func save(_ chosen: Bool, in defaults: UserDefaults?, now: Date = Date()) {
        if chosen {
            defaults?.set(now, forKey: AppGroup.Keys.minimumDay)
        } else {
            defaults?.removeObject(forKey: AppGroup.Keys.minimumDay)
        }
    }

    // MARK: - Looking back

    /// How many of the last seven days, today included, were short ones.
    /// `days` holds the start of each.
    public static func countInLastWeek(_ days: Set<Date>, today: Date, calendar: Calendar = .current) -> Int {
        let end = calendar.startOfDay(for: today)
        guard let start = calendar.date(byAdding: .day, value: -6, to: end) else { return 0 }
        return days.filter { $0 >= start && $0 <= end }.count
    }
}
