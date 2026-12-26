// VO2MaxForecast.swift
// Two futures for the runner's VO₂ max, eight weeks out: one with three
// runs a week and one if nothing changes. Each is a band, never one
// number, because the studies behind it report averages with a spread and
// people differ. Pure and Sendable, no HealthKit.
//
// Where the rates come from:
// - Gain: endurance training raised VO₂ max by 4.9 ± 1.4 ml/kg/min against
//   no-exercise controls, from a mean of 40.8. Interval training gave
//   1.2 ± 0.9 more than steady endurance training. Milanović et al.,
//   Sports Med 2015, doi:10.1007/s40279-015-0365-0. In adults over 60 the
//   gain was 16%: Huang et al., Prev Cardiol 2005,
//   doi:10.1111/j.0197-3118.2005.04324.x.
// - Loss, the smaller end: 3.93% on average up to 30 days after stopping
//   and 9.43% after that, no worse past 90 days. Zheng et al., Biomed Res
//   Int 2022, doi:10.1155/2022/2130993.
// - Loss, the larger end: 7% after 21 days and 16% after 56, then level.
//   Coyle et al., J Appl Physiol 1984, doi:10.1152/jappl.1984.57.6.1857.
// - Two sessions a week, kept hard, held a trained VO₂ max for 15 weeks.
//   Hickson and Rosenkoetter, Med Sci Sports Exerc 1981, PMID 7219129.
//
// What the studies don't say, and this assumes: a runner between no runs
// and a full week gets a share of the gain or the loss in proportion, and
// the change runs straight from today to week eight.

import Foundation

public struct VO2MaxForecast: Equatable, Sendable {

    /// Where the value may be on a day, from `low` to `high`.
    public struct Band: Equatable, Sendable {
        public let date: Date
        public let low: Double
        public let high: Double

        public var middle: Double { (low + high) / 2 }
    }

    /// What the two futures compare.
    public enum Routine: Equatable, Sendable {
        /// Runs enough already: keep going, one run a week hard, or stop.
        case regular
        /// Runs less than that: three runs a week, or as things are.
        case irregular
    }

    public static let weeks = 8
    /// Fewer readings than this in the last 90 days, or none in the last 28
    /// days, is too little to project from.
    static let minReadings = 3
    static let maxReadingAgeDays = 28

    public let routine: Routine
    /// Each starts at the last reading and ends in eight weeks, with today
    /// between them when the reading is older.
    public let running: [Band]
    public let notRunning: [Band]
    /// The average range, when the runner's age and sex are known.
    public let range: VO2MaxRange?
    let value: Double

    /// Nil when the readings are too few or too old.
    /// - Parameters:
    ///   - runs: the last 90 days of runs.
    ///   - trainingBreak: set after a week or more without a run.
    public init?(readings: [VO2MaxSnapshot], runs: [RunRecord], trainingBreak: TrainingBreak?,
                 range: VO2MaxRange?, today: Date, calendar: Calendar = .current) {
        let sorted = readings.filter { $0.date <= today }.sorted { $0.date < $1.date }
        guard let last = sorted.last,
              Self.days(from: last.date, to: today, calendar) <= Self.maxReadingAgeDays,
              sorted.filter({ Self.days(from: $0.date, to: today, calendar) <= 90 }).count >= Self.minReadings,
              let end = calendar.date(byAdding: .day, value: Self.weeks * 7, to: today)
        else { return nil }

        let perWeek = VO2MaxStep.runsPerWeek(runs, today: today, calendar: calendar)
        let routine: Routine = trainingBreak == nil && perWeek >= VO2MaxStep.regularRunsPerWeek ? .regular : .irregular
        let habit = Habit(runs: runs, today: today)
        // What the runner does now, and what the second future does.
        let now = trainingBreak == nil ? perWeek : 0
        let later = routine == .regular ? 0 : now

        /// The part of the value left on `date`, `share` of the way to
        /// having stopped.
        func left(_ curve: Loss, on date: Date, share: Double) -> Double {
            guard let habit else { return 1 }
            let atReading = Self.days(from: habit.lastKept, to: last.date, calendar)
            let onDate = Self.days(from: habit.lastKept, to: date, calendar)
            return 1 - share * (1 - (1 - curve.at(day: onDate)) / (1 - curve.at(day: atReading)))
        }

        let value = last.value
        let soFar = habit?.lossShare(runsPerWeek: now) ?? 0
        let lowToday = value * left(.larger, on: today, share: soFar)
        let highToday = value * left(.smaller, on: today, share: soFar)

        let gain = Self.gain(from: value, runsPerWeek: perWeek)
        let share = habit?.lossShare(runsPerWeek: later) ?? 0

        var start = [Band(date: last.date, low: value, high: value)]
        if Self.days(from: last.date, to: today, calendar) > 0 {
            start.append(Band(date: today, low: lowToday, high: highToday))
        }
        self.routine = routine
        self.range = range
        self.value = value
        running = start + [Self.band(on: end, low: lowToday + gain.lowerBound, high: highToday + gain.upperBound)]
        notRunning = start + [Self.band(on: end, low: value * left(.larger, on: end, share: share),
                                        high: value * left(.smaller, on: end, share: share))]
    }

    /// Eight weeks from today.
    public var runningEnd: Band { running[running.count - 1] }
    public var notRunningEnd: Band { notRunning[notRunning.count - 1] }

    // MARK: - Rates

    /// How VO₂ max falls after stopping: the share lost by a day, straight
    /// between the days the studies measured, level after the last.
    enum Loss {
        case smaller, larger

        func at(day: Int) -> Double {
            let (threeWeeks, eightWeeks) = self == .smaller ? (0.0393, 0.0943) : (0.07, 0.16)
            let day = Double(min(max(day, 0), 56))
            return day <= 21 ? threeWeeks * day / 21
                             : threeWeeks + (eightWeeks - threeWeeks) * (day - 21) / 35
        }
    }

    /// Points gained in eight weeks of three runs a week, the fewer runs
    /// the runner has now the more. Below the studies' mean fitness it's
    /// their gain as a percentage, so a low value isn't promised too much.
    static func gain(from value: Double, runsPerWeek: Double) -> ClosedRange<Double> {
        let scale = min(value / 40.8, 1)
        let trained = min(max(runsPerWeek / VO2MaxStep.regularRunsPerWeek, 0), 1)
        let low = 3.5 + (0.3 - 3.5) * trained
        let high = 6.3 + (2.1 - 6.3) * trained
        return (low * scale)...(high * scale)
    }

    /// The running the value was built on: the most runs in any 28 days of
    /// the last 90, and the last day the runner still kept that up.
    struct Habit {
        /// Hickson's two sessions a week, over 28 days.
        static let keepingRuns = 8

        let bestRuns: Int
        let lastKept: Date

        /// Nil without runs: there's nothing left to lose.
        init?(runs: [RunRecord], today: Date) {
            let dates = runs.map(\.startDate).filter { $0 <= today }.sorted()
            let counts = dates.map { end in
                dates.filter { $0 <= end && end.timeIntervalSince($0) < 28 * 86_400 }.count
            }
            guard let best = counts.max() else { return nil }
            bestRuns = min(best, Self.keepingRuns)
            guard let index = counts.lastIndex(where: { $0 >= min(best, Self.keepingRuns) }) else { return nil }
            lastKept = dates[index]
        }

        /// How much of a full stop `runsPerWeek` is, 0 to 1: nothing for a
        /// runner who keeps the habit up, all for one who drops two or more
        /// runs a week to none.
        func lossShare(runsPerWeek: Double) -> Double {
            let dropped = Double(bestRuns) - runsPerWeek * 4
            return min(max(dropped / Double(Self.keepingRuns), 0), 1)
        }
    }

    /// Two Apple Watch readings differ by about 1.3 (Apple's white paper),
    /// so no band is narrower than that.
    static let minWidth = 1.3

    private static func band(on date: Date, low: Double, high: Double) -> Band {
        let missing = max(minWidth - (high - low), 0) / 2
        return Band(date: date, low: low - missing, high: high + missing)
    }

    private static func days(from: Date, to: Date, _ calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to)).day ?? 0
    }

    // MARK: - Copy

    public var runningTitle: String {
        routine == .regular ? String(localized: "Keep running, one hard run a week")
                            : String(localized: "Three runs a week")
    }

    public var notRunningTitle: String {
        routine == .regular ? String(localized: "If you stop") : String(localized: "If nothing changes")
    }

    /// "33.1 to 35.4"
    public static func text(_ band: Band) -> String {
        let (low, high) = (number(band.low), number(band.high))
        return String(localized: "\(low) to \(high)")
    }

    /// What the two bands mean for this runner, in a sentence or two.
    public var sentence: String {
        guard let range else { return gapSentence }
        switch VO2MaxStanding(value: value, range: range).position {
        case .below:
            if let date = Self.crossing(running, at: range.lower) {
                let month = Self.month(date)
                return routine == .regular
                    ? String(localized: "If you keep running, you could reach the average range around \(month).")
                    : String(localized: "With three runs a week you could reach the average range around \(month).")
            }
            if runningEnd.high >= range.lower {
                return String(localized: "The average range is within reach in eight weeks, if you respond well to training. It may take longer.")
            }
            return String(localized: "Eight weeks closes part of the gap to the average range. The rest takes longer.")
        case .average:
            if let date = Self.crossing(notRunning, at: range.lower) {
                let month = Self.month(date)
                return routine == .regular
                    ? String(localized: "If you stop, you could drop below the average range around \(month).")
                    : String(localized: "If nothing changes, you could drop below the average range around \(month).")
            }
            return gapSentence
        case .above:
            return gapSentence
        }
    }

    private var gapSentence: String {
        let points = Self.number(runningEnd.middle - notRunningEnd.middle)
        return String(localized: "The difference between the two is about \(points) points in eight weeks.")
    }

    /// The day the middle of `bands` passes `level`, nil if it doesn't.
    static func crossing(_ bands: [Band], at level: Double) -> Date? {
        for (from, to) in zip(bands, bands.dropFirst()) {
            let (start, end) = (from.middle - level, to.middle - level)
            guard start != end, (start <= 0 && end >= 0) || (start >= 0 && end <= 0) else { continue }
            return from.date.addingTimeInterval(to.date.timeIntervalSince(from.date) * start / (start - end))
        }
        return nil
    }

    private static func month(_ date: Date) -> String { date.formatted(.dateTime.month(.wide)) }

    private static func number(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }
}
