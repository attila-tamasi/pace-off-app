// VO2MaxStanding.swift
// What a VO₂ max number means to the runner: where it stands against
// people of the same age and sex, how far it has slipped from their own
// best, and what raises it. Pure and Sendable, no HealthKit.
//
// The average range is the middle half (25th to 75th percentile) of the
// FRIEND registry's treadmill tests: Kaminsky et al., Mayo Clin Proc 2015,
// table 3, doi:10.1016/j.mayocp.2015.07.026. The registry covers ages 20
// to 79; outside it there's no range rather than a guess.

import Foundation

/// Which of the registry's two tables a runner is compared with.
public enum ReferenceSex: String, Codable, Sendable, CaseIterable {
    case female, male

    /// The runner's own pick, for when Health holds no sex.
    public static func saved(in defaults: UserDefaults?) -> ReferenceSex? {
        defaults?.string(forKey: AppGroup.Keys.vo2ReferenceSex).flatMap(ReferenceSex.init)
    }

    public func save(in defaults: UserDefaults?) {
        defaults?.set(rawValue, forKey: AppGroup.Keys.vo2ReferenceSex)
    }
}

/// The average VO₂ max range for an age group and sex, in ml/kg/min.
public struct VO2MaxRange: Equatable, Sendable {
    public let lower: Double
    public let upper: Double
    /// The decade it describes: 40...49.
    public let ages: ClosedRange<Int>

    /// 25th and 75th percentiles per decade from the twenties on.
    private static let men = [(40.1, 55.2), (35.9, 49.2), (31.9, 45.0), (27.1, 39.7), (23.7, 34.5), (20.4, 30.4)]
    private static let women = [(30.5, 44.7), (25.3, 36.1), (22.1, 32.4), (19.9, 27.6), (17.2, 23.8), (15.6, 20.8)]

    /// Nil outside the registry's ages, 20 to 79.
    public static func average(age: Int, sex: ReferenceSex) -> VO2MaxRange? {
        guard (20...79).contains(age) else { return nil }
        let decade = age / 10
        let (lower, upper) = (sex == .male ? men : women)[decade - 2]
        return VO2MaxRange(lower: lower, upper: upper, ages: (decade * 10)...(decade * 10 + 9))
    }
}

public struct VO2MaxStanding: Equatable, Sendable {

    public enum Position: Equatable, Sendable {
        case below, average, above

        public var displayName: String {
            switch self {
            case .below: String(localized: "Below average")
            case .average: String(localized: "Average")
            case .above: String(localized: "Above average")
            }
        }
    }

    public let value: Double
    public let range: VO2MaxRange

    /// `value` is judged to the one decimal the screens show.
    public init(value: Double, range: VO2MaxRange) {
        self.value = (value * 10).rounded() / 10
        self.range = range
    }

    /// Nil without a reading, an age in the registry's range or a sex.
    public init?(value: Double?, age: Int?, sex: ReferenceSex?) {
        guard let value, let age, let sex, let range = VO2MaxRange.average(age: age, sex: sex) else { return nil }
        self.init(value: value, range: range)
    }

    public var position: Position {
        if value < range.lower { return .below }
        return value > range.upper ? .above : .average
    }

    /// Points to the average range from below, or to its top from inside
    /// it. Nil above it.
    public var pointsToNext: Double? {
        switch position {
        case .below: range.lower - value
        case .average: range.upper - value
        case .above: nil
        }
    }

    /// Where the value sits on a bar whose middle half is the average
    /// range, 0 to 1, kept inside its ends.
    public var barFraction: Double {
        let fraction = 0.25 + 0.5 * (value - range.lower) / (range.upper - range.lower)
        return min(max(fraction, 0.03), 0.97)
    }
}

/// How far the runner's VO₂ max has slipped from their own best month.
public struct VO2MaxDrop: Equatable, Sendable {
    public let best: Double
    public let current: Double
    /// The middle of the best month.
    public let bestDate: Date

    public var points: Double { best - current }

    /// "Your VO₂ max is down 2.8 from your best month, September."
    public var sentence: String {
        let drop = points.formatted(.number.precision(.fractionLength(1)))
        let month = bestDate.formatted(.dateTime.month(.wide))
        return String(localized: "Your VO₂ max is down \(drop) from your best month, \(month).")
    }

    public init(best: Double, current: Double, bestDate: Date) {
        self.best = best
        self.current = current
        self.bestDate = bestDate
    }

    /// The least drop worth telling. One Apple Watch reading varies by
    /// about 1.3 between tests (Apple's white paper), so both ends are
    /// means and the gap has to beat that.
    static let minPoints = 1.5

    /// The best 30 days (two readings at least) against the mean of the
    /// last three readings within 28 days of the newest. Nil when the
    /// readings are too few or haven't dropped enough.
    public static func find(in samples: [VO2MaxSnapshot]) -> VO2MaxDrop? {
        let sorted = samples.sorted { $0.date < $1.date }
        guard let newest = sorted.last else { return nil }
        let day = 86_400.0
        let recent = sorted.suffix(3).filter { newest.date.timeIntervalSince($0.date) <= 28 * day }
        guard let recentStart = recent.first?.date else { return nil }
        let current = mean(recent)

        // Months end where the recent readings begin, so none counts twice.
        let earlier = sorted.filter { $0.date < recentStart }
        var best: (mean: Double, date: Date)?
        for (index, start) in earlier.enumerated() {
            let month = earlier[index...].prefix { $0.date.timeIntervalSince(start.date) < 30 * day }
            guard month.count >= 2, let end = month.last else { continue }
            let value = mean(Array(month))
            if value > (best?.mean ?? 0) {
                best = (value, start.date.addingTimeInterval(end.date.timeIntervalSince(start.date) / 2))
            }
        }
        guard let best, best.mean - current >= minPoints else { return nil }
        return VO2MaxDrop(best: best.mean, current: current, bestDate: best.date)
    }

    private static func mean(_ samples: [VO2MaxSnapshot]) -> Double {
        samples.map(\.value).reduce(0, +) / Double(max(samples.count, 1))
    }
}

/// What to do to raise the number, in order, from how much the runner runs
/// now. The gains named come from Milanović et al., Sports Med 2015,
/// doi:10.1007/s40279-015-0365-0.
public struct VO2MaxStep: Equatable, Sendable {
    public let title: String
    public let detail: String

    /// From here on the runner runs often enough: three a week, with room
    /// for a missed one.
    static let regularRunsPerWeek = 2.5

    /// - Parameters:
    ///   - runsPerWeek: the average over the last four weeks.
    ///   - trainingBreak: set after a week or more without a run.
    ///   - hasPlan: an active training plan already sets the runs.
    public static func steps(position: VO2MaxStanding.Position?, runsPerWeek: Double,
                             trainingBreak: TrainingBreak?, hasPlan: Bool) -> [VO2MaxStep] {
        let regular = trainingBreak == nil && runsPerWeek >= regularRunsPerWeek
        var steps: [VO2MaxStep] = []

        if trainingBreak != nil {
            steps.append(VO2MaxStep(
                title: String(localized: "Start again, easy"),
                detail: String(localized: "Two or three runs this week, 20 to 30 minutes each, slow enough to talk. Walk breaks count.")))
        } else if !regular {
            let average = runsPerWeek.formatted(.number.precision(.fractionLength(0...1)))
            steps.append(VO2MaxStep(
                title: String(localized: "Run three times a week"),
                detail: String(localized: "Your average over the last four weeks is \(average) a week. Regular easy running comes first.")))
        } else {
            steps.append(VO2MaxStep(
                title: String(localized: "Keep running every week"),
                detail: String(localized: "You run often enough. Weeks without a run are what undo it.")))
        }

        if hasPlan {
            steps.append(VO2MaxStep(
                title: String(localized: "Follow your plan's hard days"),
                detail: String(localized: "The interval and threshold sessions are already in it. Keep the easy days easy.")))
        } else {
            let session = String(localized: "4 times 3 to 4 minutes hard, with 3 minutes of easy jogging between, after a warm-up.")
            steps.append(VO2MaxStep(
                title: regular ? String(localized: "Make one run a week hard")
                               : String(localized: "After a month, make one run a week hard"),
                detail: session))
        }

        steps.append(VO2MaxStep(
            title: String(localized: "Give it a few months"),
            detail: position == .above
                ? String(localized: "You're above average. From here the gains are small, and keeping it is the win.")
                : String(localized: "In controlled studies of healthy adults, regular endurance training raised VO₂ max by about 5 points on average.")))
        return steps
    }

    /// Runs a week over the 28 days up to `today`.
    public static func runsPerWeek(_ runs: [RunRecord], today: Date, calendar: Calendar = .current) -> Double {
        let start = calendar.date(byAdding: .day, value: -28, to: today) ?? today
        return Double(runs.filter { $0.startDate > start && $0.startDate <= today }.count) / 4
    }
}
