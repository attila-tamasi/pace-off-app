// RunReviewService.swift
// Reviews runs: holds each against what its day asked for, as the run
// ledger kept it, with the heart rate and the route from Health
// (`RunReviewFacts`), and gives the coach's note for it. The verdict stays
// with the run in the ledger, so History can show it, together with Apple
// Intelligence's wording once `CoachNarrator` has an accepted one.
//
// One notification follows a run, sent from the background refresh that a
// new workout in Health starts. It carries the template's words: the model
// never runs in the background.

import Foundation

@MainActor
public final class RunReviewService {

    public static let shared = RunReviewService()

    /// A run older than this gets no notification any more.
    private static let announceWithin: TimeInterval = 12 * 3_600

    private init() {}

    // MARK: - The note

    /// What Health holds inside a run, for its review.
    public struct Measures: Sendable {
        public var zoneSeconds: [TimeInterval]?
        public var fadeSecondsPerKm: Double?
        public var fastestKmSeconds: Double?

        public init(zoneSeconds: [TimeInterval]? = nil, splits: [KilometerSplit] = [], efforts: [BestEffort] = []) {
            self.zoneSeconds = zoneSeconds
            fadeSecondsPerKm = PaceDecayAnalyser.drift(splits)
            fastestKmSeconds = efforts.first { $0.distance == .oneK }?.seconds
        }
    }

    /// The note for `run`, in the model's words when it has accepted ones.
    /// Nil when Pace Off doesn't know what the day asked for, and on iPad,
    /// which doesn't coach. Keeps the verdict in the ledger.
    public func note(for run: RunRecord, measures: Measures) async -> CoachNote? {
        guard !AppDevice.isStatisticsOnly, AppGroup.isRunnerSetUp else { return nil }
        let ledger = await RunLedger.shared.load()
        guard let asked = ledger.day(run.startDate)?.reviewable else { return nil }
        let cached = await HealthDataCache.shared.load()?.runs ?? []
        let dayRuns = cached.filter {
            Calendar.current.isDate($0.startDate, inSameDayAs: run.startDate) && $0.id != run.id
        } + [run]
        let share = measures.zoneSeconds.flatMap(EasyRunCheck.shareAboveZone2)
        let facts = RunReviewFacts(run: run, asked: asked,
                                   isMainRun: RunReviewFacts.mainRun(of: dayRuns, asked: asked)?.id == run.id,
                                   fadeSecondsPerKm: measures.fadeSecondsPerKm,
                                   fastestKmSeconds: measures.fastestKmSeconds,
                                   shareAboveZone2: share)
        let verdict = facts.verdict
        // Deleted or signed out meanwhile: keep nothing.
        guard AppGroup.isRunnerSetUp else { return nil }
        await RunLedger.shared.updateReview(of: run) { kept in
            guard var review = kept else { return LedgerReview(verdict: verdict) }
            // A read without what the verdict rests on, the route for a hard
            // session and else the heart rate, can't overrule one with it.
            let isComplete = measures.fastestKmSeconds != nil || (share != nil && !asked.hasLongEfforts)
            if isComplete { review.verdict = verdict }
            return review
        }
        let note = CoachTemplates.note(for: facts, units: .runner)
        let kept = ledger.review(of: run.id)
        guard CoachNarrator.shared.isOn, kept?.keepsOriginal != true else { return note }
        return note.reworded(by: kept?.rewording)
    }

    /// `note(for:measures:)` with the measures read from Health.
    public func note(for run: RunRecord) async -> CoachNote? {
        await note(for: run, measures: await measures(of: run, withRoute: true))
    }

    private func measures(of run: RunRecord, withRoute: Bool) async -> Measures {
        let snapshot = await HealthDataCache.shared.load()
        var zoneSeconds: [TimeInterval]?
        if let maxHR = HeartRateZones.maxHR(observed: snapshot?.maxHeartRate,
                                            age: snapshot?.userAge ?? HealthKitService.shared.userAge()) {
            let samples = await HealthKitService.shared.fetchHeartRateSamples(from: run.startDate, to: run.endDate)
            zoneSeconds = HeartRateZones(maxHR: maxHR).timeInZones(samples: samples, start: run.startDate, end: run.endDate)
        }
        guard withRoute else { return Measures(zoneSeconds: zoneSeconds) }
        let locations = await HealthKitService.shared.fetchRunLocations(for: run)
        let samples = PaceDecayAnalyser.locationSamples(from: locations.map {
            (date: $0.timestamp, lat: $0.coordinate.latitude, lon: $0.coordinate.longitude)
        })
        return Measures(
            zoneSeconds: zoneSeconds,
            splits: PaceDecayAnalyser().splits(locations: samples, splitMeters: UnitFormatter.runner.unit.meters),
            efforts: BestEfforts.efforts(route: locations.map {
                RoutePoint(time: $0.timestamp, latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
            }, runStart: run.startDate))
    }

    // MARK: - Apple Intelligence's words

    /// The note reworded by the on-device model, kept with the run. Nil
    /// when there's nothing new to show: it's reworded already, the runner
    /// wants the original, or no wording passed. Foreground only.
    public func reworded(_ note: CoachNote, for run: RunRecord) async -> CoachNote? {
        guard !note.isReworded, await RunLedger.shared.load().review(of: run.id)?.keepsOriginal != true,
              let rewording = await CoachNarrator.shared.reword(note),
              AppGroup.isRunnerSetUp
        else { return nil }
        await RunLedger.shared.updateReview(of: run) { kept in
            var review = kept ?? LedgerReview(verdict: note.verdict)
            review.rewording = rewording
            return review
        }
        return note.reworded(by: rewording)
    }

    /// The runner didn't like the model's words: the note keeps Pace Off's
    /// own from now on.
    public func keepOriginal(for run: RunRecord, verdict: RunVerdict) async {
        await RunLedger.shared.updateReview(of: run) { kept in
            var review = kept ?? LedgerReview(verdict: verdict)
            review.rewording = nil
            review.keepsOriginal = true
            return review
        }
    }

    // MARK: - The notification

    /// The runner is looking at today's note in the app: no notification.
    public func markSeen(_ run: RunRecord, verdict: RunVerdict) async {
        NotificationScheduler.shared.cancelRunReview()
        await RunLedger.shared.updateReview(of: run) { kept in
            var review = kept ?? LedgerReview(verdict: verdict)
            review.isAnnounced = true
            return review
        }
    }

    /// Sends the note of the latest run, once, from the background refresh.
    public func announceLatest(of runs: [RunRecord], now: Date = Date()) async {
        let ledger = await RunLedger.shared.load()
        guard let run = runs.max(by: { $0.startDate < $1.startDate }),
              now.timeIntervalSince(run.endDate) < Self.announceWithin,
              ledger.review(of: run.id)?.isAnnounced != true,
              let asked = ledger.day(run.startDate)?.reviewable
        else { return }
        // The route takes a while to read, and only a hard session's
        // verdict rests on it.
        let measures = await self.measures(of: run, withRoute: asked.hasLongEfforts)
        guard let note = await self.note(for: run, measures: measures) else { return }
        // A cool-down logged as its own run isn't worth a second push.
        let isExtraBesideAnother = note.verdict == .unplanned
            && runs.contains { $0.id != run.id && Calendar.current.isDate($0.startDate, inSameDayAs: run.startDate) }
        guard !isExtraBesideAnother, !Task.isCancelled else { return }
        await RunLedger.shared.updateReview(of: run) { kept in
            var review = kept ?? LedgerReview(verdict: note.verdict)
            review.isAnnounced = true
            return review
        }
        NotificationScheduler.shared.notifyRunReview(note)
    }
}
