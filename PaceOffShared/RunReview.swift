// RunReview.swift
// How a run went against what it was for. Pace Off wrote the day's
// prescription, so it can hold the run against it: the distance, the pace
// band, the time above zone 2 on an easy day. The verdict is decided here,
// by plain rules; `CoachTemplates` puts it into words and the on-device
// model may at most reword those. Pure and Sendable.

import Foundation

public enum RunVerdict: String, Codable, Sendable, CaseIterable {
    case onPlan
    case tooFast
    case tooSlow
    case cutShort
    case wentLong
    case easyTooHard
    /// A run nobody asked for: on a rest day, or beside the day's own run.
    case unplanned

    /// Whether the day's run was done, as Today's "Target hit" has it: a
    /// run at the wrong pace is still done. Nil for an unplanned run.
    public var isHit: Bool? {
        switch self {
        case .unplanned: nil
        case .cutShort: false
        default: true
        }
    }

    /// The verdict in a word or two, for a list row.
    public var label: String {
        switch self {
        case .onPlan: String(localized: "On plan")
        case .tooFast: String(localized: "Too fast")
        case .tooSlow: String(localized: "Slower than planned")
        case .cutShort: String(localized: "Cut short")
        case .wentLong: String(localized: "Longer than asked")
        case .easyTooHard: String(localized: "Too hard for an easy run")
        case .unplanned: String(localized: "Extra run")
        }
    }
}

public struct RunReviewFacts: Sendable, Equatable {

    /// What the day asked for before the run.
    public let asked: LedgerPrescription
    public let distanceMeters: Double
    public let durationSeconds: Double
    /// Seconds per km, nil without a distance.
    public let averagePace: Double?
    /// The last third's pace against the first's, seconds per km, positive
    /// when slower (`PaceDecayAnalyser.drift`). Nil without a route.
    public let fadeSecondsPerKm: Double?
    /// The fastest km inside the run, for a session whose average includes
    /// the warm-up. Nil without a route.
    public let fastestKmSeconds: Double?
    /// The share of the run in zone 3 or above, nil without heart rate.
    public let shareAboveZone2: Double?
    /// The day's longest run is the one held against the prescription, as
    /// `DayPrescription.isDone` has it; any other is an extra.
    public let isMainRun: Bool
    public let verdict: RunVerdict

    /// GPS and a stoplight move an average this much.
    static let paceTolerance = 0.02
    /// Slower than an easy band is no fault until it's this much slower.
    static let easySlowTolerance = 0.08
    /// Longer than asked, from both a fifth and a km more.
    static let longFactor = 1.2
    static let longMeters = 1_000.0

    public init(run: RunRecord,
                asked: LedgerPrescription,
                isMainRun: Bool = true,
                fadeSecondsPerKm: Double? = nil,
                fastestKmSeconds: Double? = nil,
                shareAboveZone2: Double? = nil) {
        self.asked = asked
        distanceMeters = run.distanceMeters
        durationSeconds = run.durationSeconds
        averagePace = run.distanceMeters > 0 ? run.averagePace ?? run.durationSeconds / run.distanceKm : nil
        self.fadeSecondsPerKm = fadeSecondsPerKm
        self.fastestKmSeconds = fastestKmSeconds
        self.shareAboveZone2 = shareAboveZone2
        self.isMainRun = isMainRun
        verdict = Self.verdict(asked: asked, isMainRun: isMainRun, meters: run.distanceMeters,
                               seconds: run.durationSeconds, averagePace: averagePace,
                               fastestKm: fastestKmSeconds, shareAboveZone2: shareAboveZone2)
    }

    /// The day's pace band, when it has one.
    public var paceBand: ClosedRange<Double>? { asked.paceBand }

    private static func verdict(asked: LedgerPrescription, isMainRun: Bool, meters: Double, seconds: Double,
                                averagePace: Double?, fastestKm: Double?, shareAboveZone2: Double?) -> RunVerdict {
        guard isMainRun, asked.kind == .run || asked.kind == .race else { return .unplanned }
        guard asked.isMet(meters: meters, seconds: seconds) else { return .cutShort }
        // Asked for by time, any pace and any extra minute is fine; and a
        // race is judged by nothing but its finish.
        guard asked.durationSeconds == nil, asked.kind == .run, let distance = asked.distanceMeters else { return .onPlan }

        let extra = meters - distance
        let isLong = extra >= longMeters && meters >= distance * longFactor
        // Past the single-run cap is the one with a risk, so it goes first.
        if isLong, asked.cappedAtMeters != nil { return .wentLong }
        if asked.isMeantEasy, let shareAboveZone2, shareAboveZone2 > EasyRunCheck.maxShareAboveZone2 { return .easyTooHard }
        if let band = asked.paceBand {
            if asked.isEvenPaced, let averagePace {
                if averagePace < band.lowerBound * (1 - paceTolerance) { return .tooFast }
                if averagePace > band.upperBound * (1 + easySlowTolerance) { return isLong ? .wentLong : .tooSlow }
            } else if asked.hasLongEfforts, let fastestKm, fastestKm > band.upperBound * (1 + paceTolerance) {
                return .tooSlow
            }
        }
        return isLong ? .wentLong : .onPlan
    }

    /// Of a day's runs, the one held against the prescription: the longest,
    /// by time on a day that asked for time.
    public static func mainRun(of runs: [RunRecord], asked: LedgerPrescription) -> RunRecord? {
        asked.durationSeconds == nil
            ? runs.max { $0.distanceMeters < $1.distanceMeters }
            : runs.max { $0.durationSeconds < $1.durationSeconds }
    }

    /// Verdicts for every run in `runs` whose day the ledger knows, by run
    /// id: the one kept with the run when it was reviewed with its heart
    /// rate, else the one its distance and pace give. For lists.
    public static func verdicts(for runs: [RunRecord], ledger: RunLedgerFile,
                                calendar: Calendar = .current) -> [UUID: RunVerdict] {
        let asked = Dictionary(ledger.days.compactMap { day in day.reviewable.map { (day.day, $0) } },
                               uniquingKeysWith: { $1 })
        let kept = Dictionary(ledger.runs.compactMap { run in run.review.map { (run.id, $0.verdict) } },
                              uniquingKeysWith: { $1 })
        var found: [UUID: RunVerdict] = [:]
        for (day, dayRuns) in Dictionary(grouping: runs, by: { calendar.startOfDay(for: $0.startDate) }) {
            guard let asked = asked[day] else { continue }
            let main = mainRun(of: dayRuns, asked: asked)?.id
            for run in dayRuns {
                let plain = RunReviewFacts(run: run, asked: asked, isMainRun: run.id == main).verdict
                // A later, longer run turns the one reviewed before it into
                // an extra, whatever was kept.
                let stillStands = kept[run.id].map { ($0 == .unplanned) == (plain == .unplanned) } ?? false
                found[run.id] = stillStands ? kept[run.id] : plain
            }
        }
        return found
    }
}

extension LedgerPrescription {

    public var paceBand: ClosedRange<Double>? {
        guard let fast = paceMinSecPerKm, let slow = paceMaxSecPerKm, fast > 0, slow >= fast else { return nil }
        return fast...slow
    }

    /// `DayPrescription.isMet(by:)`, from what the ledger kept.
    public func isMet(meters: Double, seconds: Double) -> Bool {
        if let durationSeconds {
            return seconds >= doneSeconds ?? durationSeconds * MinimumDay.completionFraction
        }
        guard let distanceMeters, distanceMeters > 0 else { return false }
        return meters >= distanceMeters * (source == .plan ? DayPrescription.planCompletionFraction
                                                           : DayPrescription.targetCompletionFraction)
    }

    /// A run at the pace band from start to finish, so its average can be
    /// held against the band. The other sessions have a warm-up and breaks.
    var isEvenPaced: Bool {
        kind == .run && (workoutKind == .easy || workoutKind == .long || workoutKind == .strides)
    }

    /// A session whose hard parts last a km or more: its fastest km shows
    /// whether they were run at the pace. Intervals can be shorter.
    var hasLongEfforts: Bool {
        workoutKind == .tempo || workoutKind == .threshold || workoutKind == .marathonPace
    }

    /// An easy or long plan run, or any run on a yellow or red day.
    var isMeantEasy: Bool {
        guard kind == .run, durationSeconds == nil else { return false }
        return readiness == .yellow || readiness == .red || workoutKind == .easy || workoutKind == .long
    }
}
