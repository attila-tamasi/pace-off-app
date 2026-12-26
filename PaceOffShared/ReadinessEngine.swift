// ReadinessEngine.swift
// Pure-function daily readiness traffic light (SPEC §A).
// Compares today's HRV (SDNN), resting heart rate and last night's time
// asleep against rolling personal baselines and grades the day green /
// yellow / red with one supporting sentence. The verdict feeds
// PushTargetEngine and DayPrescription.
// No HealthKit imports — testable on any platform.

import Foundation

// MARK: - Output types

public enum ReadinessLevel: String, Codable, Sendable {
    case green
    case yellow
    case red
}

/// The traffic light plus the numbers behind it, so the UI can show both
/// the verdict and the "why" without re-deriving anything.
public struct DailyReadiness: Codable, Sendable, Equatable {
    public let level: ReadinessLevel
    /// One supporting sentence ("HRV is below your baseline, so make it an easy day.").
    public let sentence: String
    public let hrvMs: Double?
    public let hrvBaselineMs: Double?
    public let restingHR: Double?
    public let restingHRBaseline: Double?
    /// Last night's time asleep and the runner's 14-night average, in
    /// hours. Nil without enough nights.
    public let sleepHours: Double?
    public let sleepBaselineHours: Double?
    /// The runner's own answer this morning (`CheckIn`), nil when skipped.
    public let feeling: CheckInFeeling?
    public let computedAt: Date

    public init(
        level: ReadinessLevel,
        sentence: String,
        hrvMs: Double? = nil,
        hrvBaselineMs: Double? = nil,
        restingHR: Double? = nil,
        restingHRBaseline: Double? = nil,
        sleepHours: Double? = nil,
        sleepBaselineHours: Double? = nil,
        feeling: CheckInFeeling? = nil,
        computedAt: Date = Date()
    ) {
        self.level = level
        self.sentence = sentence
        self.hrvMs = hrvMs
        self.hrvBaselineMs = hrvBaselineMs
        self.restingHR = restingHR
        self.restingHRBaseline = restingHRBaseline
        self.sleepHours = sleepHours
        self.sleepBaselineHours = sleepBaselineHours
        self.feeling = feeling
        self.computedAt = computedAt
    }
}

// MARK: - Engine

public struct ReadinessEngine: Sendable {

    public struct Inputs: Sendable {
        public let today: Date
        public let hrv: [HRVSnapshot]                            // trailing ~35 days
        public let restingHeartRate: [RestingHeartRateSnapshot]  // trailing 14 days
        public let sleep: [SleepNight]                           // trailing ~16 nights
        /// Today's check-in answer, nil when the runner skipped it.
        public let feeling: CheckInFeeling?

        public init(
            today: Date = Date(),
            hrv: [HRVSnapshot],
            restingHeartRate: [RestingHeartRateSnapshot],
            sleep: [SleepNight] = [],
            feeling: CheckInFeeling? = nil
        ) {
            self.today = today
            self.hrv = hrv
            self.restingHeartRate = restingHeartRate
            self.sleep = sleep
            self.feeling = feeling
        }
    }

    // Baseline windows. HRV needs a longer memory than RHR because single
    // nights are noisy; RHR reuses the 14-day window the app already fetches.
    static let hrvBaselineWindowDays = 30
    static let rhrBaselineWindowDays = 14
    /// Distinct days of history required before a baseline is trusted.
    /// Below these the signal is silently dropped rather than guessed at.
    static let minHRVBaselineDays = 7
    static let minRHRBaselineDays = 5
    static let sleepBaselineWindowDays = 14
    static let minSleepBaselineNights = 5

    // Deviation thresholds, as fractions of baseline. HRV drops are graded
    // more leniently than RHR rises because overnight SDNN swings ±10% on
    // perfectly normal days.
    static let hrvYellowDrop = 0.10   // ≥10% below baseline → yellow
    static let hrvRedDrop = 0.20      // ≥20% below baseline → red
    static let rhrYellowRise = 0.04   // ≥4% above baseline → yellow
    static let rhrRedRise = 0.08      // ≥8% above baseline → red
    static let sleepYellowShort = 0.15 // ≥15% less than usual → yellow
    static let sleepRedShort = 0.30    // ≥30% less than usual → red

    public init() {}

    /// Grade the day. Returns nil when neither signal has enough history —
    /// callers hide the readiness surface entirely rather than show a guess.
    public func compute(_ inputs: Inputs) -> DailyReadiness? {
        let hrvReading = todayValueAndBaseline(
            dailyMeans(inputs.hrv.map { ($0.date, $0.sdnnMs) }),
            today: inputs.today,
            baselineWindowDays: Self.hrvBaselineWindowDays,
            minBaselineDays: Self.minHRVBaselineDays
        )
        let rhrReading = todayValueAndBaseline(
            dailyMeans(inputs.restingHeartRate.map { ($0.date, $0.bpm) }),
            today: inputs.today,
            baselineWindowDays: Self.rhrBaselineWindowDays,
            minBaselineDays: Self.minRHRBaselineDays
        )

        let sleepReading = lastNightAndBaseline(inputs.sleep, today: inputs.today)

        // Severity per signal: 0 green, 1 yellow, 2 red; nil = no data.
        let hrvSeverity: Int? = hrvReading.map { reading in
            let drop = 1.0 - reading.value / reading.baseline
            if drop >= Self.hrvRedDrop { return 2 }
            if drop >= Self.hrvYellowDrop { return 1 }
            return 0
        }
        let rhrSeverity: Int? = rhrReading.map { reading in
            let rise = reading.value / reading.baseline - 1.0
            if rise >= Self.rhrRedRise { return 2 }
            if rise >= Self.rhrYellowRise { return 1 }
            return 0
        }

        let sleepSeverity: Int? = sleepReading.map { reading in
            let short = 1.0 - reading.value / reading.baseline
            if short >= Self.sleepRedShort { return 2 }
            if short >= Self.sleepYellowShort { return 1 }
            return 0
        }

        // The runner's word: tired or sore is one signal off, unwell is red
        // on its own, and fresh never lifts what the watch says.
        let feelingSeverity = inputs.feeling?.severity

        guard hrvSeverity != nil || rhrSeverity != nil || sleepSeverity != nil || feelingSeverity != nil
        else { return nil }

        // Worst signal wins; two independently degraded signals escalate to
        // red even if each alone is only yellow.
        let known = [hrvSeverity, rhrSeverity, sleepSeverity, feelingSeverity].compactMap { $0 }
        var combined = known.max() ?? 0
        if known.filter({ $0 >= 1 }).count >= 2 {
            combined = 2
        }

        let level: ReadinessLevel
        switch combined {
        case 0: level = .green
        case 1: level = .yellow
        default: level = .red
        }

        return DailyReadiness(
            level: level,
            sentence: sentence(level: level, hrvSeverity: hrvSeverity, rhrSeverity: rhrSeverity,
                               sleepSeverity: sleepSeverity, feeling: inputs.feeling),
            hrvMs: hrvReading?.value,
            hrvBaselineMs: hrvReading?.baseline,
            restingHR: rhrReading?.value,
            restingHRBaseline: rhrReading?.baseline,
            sleepHours: sleepReading.map { $0.value / 3600 },
            sleepBaselineHours: sleepReading.map { $0.baseline / 3600 },
            feeling: inputs.feeling,
            computedAt: inputs.today
        )
    }

    // MARK: - Copy

    private func sentence(level: ReadinessLevel, hrvSeverity: Int?, rhrSeverity: Int?,
                          sleepSeverity: Int?, feeling: CheckInFeeling?) -> String {
        let hrvOff = (hrvSeverity ?? 0) >= 1
        let rhrOff = (rhrSeverity ?? 0) >= 1
        let sleepOff = (sleepSeverity ?? 0) >= 1
        if feeling == .unwell { return String(localized: "You said you're unwell, so rest today.") }
        let feelingCause: String? = switch feeling {
        case .tired?: String(localized: "you feel tired")
        case .sore?: String(localized: "you feel sore")
        default: nil
        }
        switch level {
        case .green:
            return String(localized: "Recovery is on baseline. You're clear to push.")
        case .yellow:
            if hrvOff { return String(localized: "HRV is below your baseline, so make it an easy day.") }
            if rhrOff { return String(localized: "Resting heart rate is above your baseline, so keep it easy.") }
            if sleepOff { return String(localized: "You slept less than usual last night, so keep it easy.") }
            if let feeling {
                return String(localized: "You said you're \(feeling.displayName.lowercased()), so keep it easy.")
            }
            return String(localized: "Recovery is a little off, so keep it easy.")
        case .red:
            let causes = [hrvOff ? String(localized: "HRV down") : nil,
                          rhrOff ? String(localized: "resting heart rate up") : nil,
                          sleepOff ? String(localized: "short sleep") : nil,
                          feelingCause].compactMap { $0 }
            if causes.count >= 2 {
                let head = causes.dropLast().joined(separator: ", ")
                let list = String(localized: "\(head) and \(causes[causes.count - 1])")
                let capitalized = String(list.prefix(1)).uppercased() + String(list.dropFirst())
                return String(localized: "\(capitalized). Your body is asking for rest.")
            }
            if hrvOff { return String(localized: "HRV is well below your baseline, so rest or keep it very easy.") }
            if rhrOff { return String(localized: "Resting heart rate is well above your baseline, so rest or keep it very easy.") }
            return String(localized: "You slept much less than usual last night, so rest or keep it very easy.")
        }
    }

    // MARK: - Helpers (internal access for testing)

    /// Collapse raw samples to one mean value per calendar day, sorted
    /// ascending. Overnight HRV can log several readings; days compare
    /// fairly only when each contributes a single number.
    func dailyMeans(_ samples: [(date: Date, value: Double)]) -> [(day: Date, value: Double)] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: samples) { cal.startOfDay(for: $0.date) }
        return grouped
            .map { day, entries in
                (day: day, value: entries.map { $0.value }.reduce(0, +) / Double(entries.count))
            }
            .sorted { $0.day < $1.day }
    }

    /// The grade a night of `hours` asleep gets against a `baseline` of
    /// hours, as the engine grades it.
    public static func sleepLevel(hours: Double, baseline: Double) -> ReadinessLevel {
        guard baseline > 0 else { return .green }
        let short = 1.0 - hours / baseline
        if short >= sleepRedShort { return .red }
        if short >= sleepYellowShort { return .yellow }
        return .green
    }

    /// "7:05": hours and minutes.
    public static func sleepText(hours: Double) -> String {
        let minutes = Int((hours * 60).rounded())
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    /// Last night's time asleep (the night that ended today) and the mean
    /// of the 14 nights before it, in seconds. Nil without last night or
    /// with fewer than 5 nights behind it.
    func lastNightAndBaseline(_ nights: [SleepNight], today: Date) -> (value: Double, baseline: Double)? {
        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: today)
        guard let windowStart = cal.date(byAdding: .day, value: -Self.sleepBaselineWindowDays, to: startOfToday),
              let lastNight = nights.last(where: { cal.isDate($0.night, inSameDayAs: startOfToday) }),
              lastNight.asleepSeconds > 0
        else { return nil }
        let before = nights.filter { $0.night >= windowStart && $0.night < startOfToday && $0.asleepSeconds > 0 }
        guard before.count >= Self.minSleepBaselineNights else { return nil }
        let baseline = before.map(\.asleepSeconds).reduce(0, +) / Double(before.count)
        guard baseline > 0 else { return nil }
        return (lastNight.asleepSeconds, baseline)
    }

    /// Pick "today's" reading and the rolling baseline it compares against.
    /// Today's reading may come from yesterday's calendar day — overnight
    /// values often carry the previous day's timestamp — but never older.
    /// Baseline = mean of the daily values in the trailing window, excluding
    /// the day used as today's reading. Nil when either side is missing.
    func todayValueAndBaseline(
        _ days: [(day: Date, value: Double)],
        today: Date,
        baselineWindowDays: Int,
        minBaselineDays: Int
    ) -> (value: Double, baseline: Double)? {
        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: today)
        guard let yesterday = cal.date(byAdding: .day, value: -1, to: startOfToday),
              let windowStart = cal.date(byAdding: .day, value: -baselineWindowDays, to: startOfToday)
        else { return nil }

        guard let current = days.last(where: { $0.day == startOfToday || $0.day == yesterday })
        else { return nil }

        let baselineDays = days.filter {
            $0.day >= windowStart && $0.day < startOfToday && $0.day != current.day
        }
        guard baselineDays.count >= minBaselineDays else { return nil }

        let baseline = baselineDays.map { $0.value }.reduce(0, +) / Double(baselineDays.count)
        guard baseline > 0 else { return nil }
        return (current.value, baseline)
    }
}
