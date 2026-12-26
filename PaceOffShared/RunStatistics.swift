// RunStatistics.swift
// The numbers behind the iPad's Statistics screen: a range's totals next to
// the same stretch before it, distance per day, week or month, how pace,
// heart rate and cadence moved, and this year's distance against last
// year's to the same day. Pure and Sendable: metres, seconds and dates in,
// the same out.

import Foundation

/// How far back the statistics look.
public enum StatisticsRange: String, CaseIterable, Identifiable, Codable, Sendable {
    case month
    case threeMonths
    case year
    case all

    public var id: String { rawValue }

    /// What one bar of the distance chart stands for.
    public var bucket: Calendar.Component {
        switch self {
        case .month:       return .day
        case .threeMonths: return .weekOfYear
        case .year, .all:  return .month
        }
    }

    /// What one point of a run trend averages: a single run's day up to
    /// three months, a month past that.
    public var runStep: Calendar.Component { bucket == .month ? .month : .day }

    /// What one point of a Health reading's trend averages.
    public var readingStep: Calendar.Component {
        switch self {
        case .month, .threeMonths: return .day
        case .year:                return .weekOfYear
        case .all:                 return .month
        }
    }

    /// The first moment of the range: the last 30 days, 13 whole weeks or
    /// 12 whole months, the current one included; for `all`, the month of
    /// the first run.
    public func start(today: Date, firstRun: Date?, calendar: Calendar = .current) -> Date {
        let startOfToday = calendar.startOfDay(for: today)
        switch self {
        case .month:
            return calendar.date(byAdding: .day, value: -29, to: startOfToday) ?? startOfToday
        case .threeMonths:
            let week = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? startOfToday
            return calendar.date(byAdding: .weekOfYear, value: -12, to: week) ?? week
        case .year:
            let month = calendar.dateInterval(of: .month, for: today)?.start ?? startOfToday
            return calendar.date(byAdding: .month, value: -11, to: month) ?? month
        case .all:
            let first = min(firstRun ?? today, today)
            return calendar.dateInterval(of: .month, for: first)?.start ?? startOfToday
        }
    }

    /// The date one range earlier. Nil for `all`, which has nothing before it.
    func shiftedBack(_ date: Date, calendar: Calendar) -> Date? {
        switch self {
        case .month:       return calendar.date(byAdding: .day, value: -30, to: date)
        case .threeMonths: return calendar.date(byAdding: .weekOfYear, value: -13, to: date)
        case .year:        return calendar.date(byAdding: .month, value: -12, to: date)
        case .all:         return nil
        }
    }
}

/// One dated value of a trend line.
public struct StatisticsPoint: Equatable, Identifiable, Sendable {
    public let date: Date
    public let value: Double
    public var id: Date { date }

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

public struct RunStatistics: Equatable, Sendable {

    public struct Totals: Equatable, Sendable {
        public let runCount: Int
        public let meters: Double
        public let seconds: Double
        public let longestMeters: Double
        /// Time over distance, so a long run weighs more than a short one.
        /// Runs without a distance are left out. Nil without any.
        public let secondsPerKm: Double?

        public init(_ runs: [RunRecord]) {
            runCount = runs.count
            meters = runs.reduce(0) { $0 + $1.distanceMeters }
            seconds = runs.reduce(0) { $0 + $1.durationSeconds }
            longestMeters = runs.map(\.distanceMeters).max() ?? 0
            secondsPerKm = RunStatistics.pace(runs)
        }
    }

    /// One bar of the distance chart.
    public struct Bucket: Equatable, Identifiable, Sendable {
        /// Start of the day, week or month.
        public let start: Date
        public let runCount: Int
        public let meters: Double
        public var id: Date { start }
    }

    /// This year's running distance added up, day by day, next to last
    /// year's.
    public struct YearComparison: Equatable, Sendable {
        /// Metres run so far on each day with a run, from 0 on 1 January to
        /// today.
        public let thisYear: [StatisticsPoint]
        /// Last year's whole line, each day moved onto this year's calendar
        /// so both share an axis. Empty when last year has no run.
        public let lastYear: [StatisticsPoint]
        public let metersThisYear: Double
        /// Metres run last year up to the same day. Nil when last year has
        /// no run at all.
        public let metersLastYearToDate: Double?
    }

    public let range: StatisticsRange
    public let start: Date
    public let totals: Totals
    /// The same stretch of days just before, up to the same point in it, so
    /// an unfinished week or month is measured against an equally
    /// unfinished one. Nil for `all`, and when no run is that old: a
    /// comparison with days before the runner's first run says nothing.
    public let previous: Totals?
    /// Every day, week or month of the range, empty ones included, oldest
    /// first.
    public let buckets: [Bucket]
    /// Seconds per km, bpm and steps per minute. A point per run up to
    /// three months; past that a point per month, or a year of runs would
    /// be a cloud rather than a trend.
    public let pace: [StatisticsPoint]
    public let heartRate: [StatisticsPoint]
    public let cadence: [StatisticsPoint]
    /// The whole year whatever the range, as its title says.
    public let years: YearComparison

    public init(runs: [RunRecord], range: StatisticsRange, today: Date = Date(), calendar: Calendar = .current) {
        let past = runs.filter { $0.startDate <= today }.sorted { $0.startDate < $1.startDate }
        let start = range.start(today: today, firstRun: past.first?.startDate, calendar: calendar)
        let inRange = past.filter { $0.startDate >= start }

        self.range = range
        self.start = start
        totals = Totals(inRange)
        if let previousStart = range.shiftedBack(start, calendar: calendar),
           let previousEnd = range.shiftedBack(today, calendar: calendar),
           let first = past.first?.startDate, first <= previousEnd {
            previous = Totals(past.filter { $0.startDate >= previousStart && $0.startDate <= previousEnd })
        } else {
            previous = nil
        }

        let byBucket = Dictionary(grouping: inRange) {
            calendar.dateInterval(of: range.bucket, for: $0.startDate)?.start ?? $0.startDate
        }
        var buckets: [Bucket] = []
        var cursor = calendar.dateInterval(of: range.bucket, for: start)?.start ?? start
        while cursor <= today {
            let runs = byBucket[cursor] ?? []
            buckets.append(Bucket(start: cursor, runCount: runs.count,
                                  meters: runs.reduce(0) { $0 + $1.distanceMeters }))
            guard let next = calendar.date(byAdding: range.bucket, value: 1, to: cursor), next > cursor else { break }
            cursor = next
        }
        self.buckets = buckets

        let groups: [(date: Date, runs: [RunRecord])] = range.runStep == .month
            ? byBucket.map { (date: $0.key, runs: $0.value) }.sorted { $0.date < $1.date }
            : inRange.map { (date: $0.startDate, runs: [$0]) }
        pace = groups.compactMap { group in
            Self.pace(group.runs).map { StatisticsPoint(date: group.date, value: $0) }
        }
        heartRate = groups.compactMap { group in
            Self.timeWeightedMean(group.runs, \.averageHeartRate).map { StatisticsPoint(date: group.date, value: $0) }
        }
        cadence = groups.compactMap { group in
            Self.timeWeightedMean(group.runs, \.averageCadenceSpm).map { StatisticsPoint(date: group.date, value: $0) }
        }
        years = Self.compareYears(past, today: today, calendar: calendar)
    }

    // MARK: - Comparison

    /// The change from `before` to `now` as a share of `before` (0.12 is
    /// 12% more). Nil when there's nothing to compare with.
    public static func change(from before: Double?, to now: Double) -> Double? {
        guard let before, before > 0 else { return nil }
        return (now - before) / before
    }

    // MARK: - Health readings

    /// Dated readings (VO₂ max, resting heart rate, HRV) as one mean per
    /// day; per week over a year; per month over everything. Readings
    /// outside the range are left out, and no point is dated before it.
    public static func means(_ samples: [(date: Date, value: Double)], range: StatisticsRange, start: Date,
                             today: Date = Date(), calendar: Calendar = .current) -> [StatisticsPoint] {
        let grouped = Dictionary(grouping: samples.filter { $0.date >= start && $0.date <= today }) {
            calendar.dateInterval(of: range.readingStep, for: $0.date)?.start ?? $0.date
        }
        return grouped
            .map { group, readings in
                StatisticsPoint(date: max(group, start),
                                value: readings.map(\.value).reduce(0, +) / Double(readings.count))
            }
            .sorted { $0.date < $1.date }
    }

    // MARK: - Pace axis

    /// Round paces around every value, for an axis: whole steps of 5 seconds
    /// to an hour, five marks at most and two at least, lowest first. Empty
    /// without values.
    public static func paceTicks(_ seconds: [Double]) -> [Double] {
        guard let low = seconds.min(), let high = seconds.max(), low.isFinite, high.isFinite else { return [] }
        let steps: [Double] = [5, 10, 15, 30, 60, 120, 300, 600, 1_200, 3_600]
        for step in steps {
            let first = (low / step).rounded(.down)
            let last = max((high / step).rounded(.up), first + 1)
            if last - first <= 4 { return stride(from: first, through: last, by: 1).map { $0 * step } }
        }
        return [low, high]
    }

    // MARK: - Helpers

    static func pace(_ runs: [RunRecord]) -> Double? {
        let measured = runs.filter { $0.distanceMeters > 0 && $0.durationSeconds > 0 }
        let meters = measured.reduce(0) { $0 + $1.distanceMeters }
        guard meters > 0 else { return nil }
        return measured.reduce(0) { $0 + $1.durationSeconds } / (meters / 1000)
    }

    private static func timeWeightedMean(_ runs: [RunRecord], _ value: KeyPath<RunRecord, Double?>) -> Double? {
        var total = 0.0, seconds = 0.0
        for run in runs {
            guard let reading = run[keyPath: value], reading > 0, run.durationSeconds > 0 else { continue }
            total += reading * run.durationSeconds
            seconds += run.durationSeconds
        }
        return seconds > 0 ? total / seconds : nil
    }

    private static func compareYears(_ runs: [RunRecord], today: Date, calendar: Calendar) -> YearComparison {
        let startOfToday = calendar.startOfDay(for: today)
        guard let year = calendar.dateInterval(of: .year, for: today)?.start,
              let lastYear = calendar.date(byAdding: .year, value: -1, to: year)
        else { return YearComparison(thisYear: [], lastYear: [], metersThisYear: 0, metersLastYearToDate: nil) }

        let current = runs.filter { $0.startDate >= year }
        let before = runs.filter { $0.startDate >= lastYear && $0.startDate < year }
        // The same moment a year ago; 29 February falls back to the 28th.
        let sameMoment = calendar.date(byAdding: .year, value: -1, to: today) ?? today
        let lastDay = calendar.date(byAdding: .day, value: -1, to: calendar.date(byAdding: .year, value: 1, to: year) ?? year) ?? year

        func line(_ runs: [RunRecord], from start: Date, until end: Date) -> [StatisticsPoint] {
            var total = 0.0
            var points = [StatisticsPoint(date: year, value: 0)]
            for run in runs {
                total += run.distanceMeters
                let offset = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: run.startDate)).day ?? 0
                // A leap year's 31 December is day 366: it shares the last
                // day of a shorter year.
                let day = min(calendar.date(byAdding: .day, value: offset, to: year) ?? year, end)
                if points[points.count - 1].date == day { points.removeLast() }
                points.append(StatisticsPoint(date: day, value: total))
            }
            if points[points.count - 1].date < end { points.append(StatisticsPoint(date: end, value: total)) }
            return points
        }

        return YearComparison(
            thisYear: line(current, from: year, until: startOfToday),
            lastYear: before.isEmpty ? [] : line(before, from: lastYear, until: lastDay),
            metersThisYear: current.reduce(0) { $0 + $1.distanceMeters },
            metersLastYearToDate: before.isEmpty ? nil
                : before.filter { $0.startDate <= sameMoment }.reduce(0) { $0 + $1.distanceMeters }
        )
    }
}

// MARK: - The runs list

/// The orders the iPad's list of runs can take.
public enum RunListOrder: String, CaseIterable, Identifiable, Codable, Sendable {
    case newest
    case longest
    case fastest

    public var id: String { rawValue }

    /// The runs in this order. `fastest` leaves out runs without a pace.
    public func sorted(_ runs: [RunRecord]) -> [RunRecord] {
        switch self {
        case .newest:
            return runs.sorted { $0.startDate > $1.startDate }
        case .longest:
            return runs.sorted { $0.distanceMeters > $1.distanceMeters }
        case .fastest:
            return runs.filter { ($0.averagePace ?? 0) > 0 }
                .sorted { ($0.averagePace ?? 0) < ($1.averagePace ?? 0) }
        }
    }
}

/// A calendar month of runs, newest first, with its totals.
public struct RunMonth: Equatable, Identifiable, Sendable {
    public let start: Date
    public let runs: [RunRecord]
    public var id: Date { start }
    public var meters: Double { runs.reduce(0) { $0 + $1.distanceMeters } }

    public static func months(_ runs: [RunRecord], calendar: Calendar = .current) -> [RunMonth] {
        Dictionary(grouping: runs) { calendar.dateInterval(of: .month, for: $0.startDate)?.start ?? $0.startDate }
            .map { RunMonth(start: $0.key, runs: $0.value.sorted { $0.startDate > $1.startDate }) }
            .sorted { $0.start > $1.start }
    }
}
