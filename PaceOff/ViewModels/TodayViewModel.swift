// TodayViewModel.swift
// State container for the Today screen. Owns the latest computed RunTarget.

import Foundation
import SwiftUI
import UIKit
import CoreLocation
import Observation
import WidgetKit

@MainActor
@Observable
public final class TodayViewModel {

    public private(set) var target: RunTarget?
    /// The day's one prescription (`DayPrescription`): the plan's run as
    /// readiness changed it, rest on a plan rest day, or the daily target.
    /// Today's hero, its badge, the pushes and the widget all show this.
    public private(set) var prescription: DayPrescription?
    /// True once Health has been read and holds no run to base a target
    /// on. Today then shows how to log a first run, and nothing is pushed.
    public private(set) var needsFirstRun: Bool = false
    /// A strength workout in Health already covered today's plan session.
    public private(set) var strengthDoneToday: Bool = false
    /// The plan had only rest since the last run (`PlanDayStatus`): nothing was missed.
    public private(set) var onlyRestSinceLastRun: Bool = false
    public private(set) var voiceLine: String = "Sync with Apple Health to compute your push."
    /// The voice line on screen is the on-device model's wording.
    public private(set) var voiceLineIsReworded: Bool = false
    public private(set) var notificationLine: String = ""
    public private(set) var yesterday: RunRecord?
    public private(set) var todayRun: RunRecord?
    /// The coach's note on today's run, nil until it's been reviewed.
    public private(set) var todayNote: CoachNote?
    /// Why today's prescription is what it is, strongest reason first.
    public private(set) var reasons: [DayReason] = []
    public private(set) var currentVO2Max: Double?
    public private(set) var currentStreak: Int = 0
    /// A week or more without a run. Nil while running, once today has a
    /// run, and when the runner said they're unwell.
    public private(set) var trainingBreak: TrainingBreak?
    /// The last run before today, however long ago.
    public private(set) var lastRunDate: Date?
    /// Where the latest VO₂ max stands for the runner's age and sex. Nil
    /// when either is unknown.
    public private(set) var vo2Standing: VO2MaxStanding?
    /// Set when VO₂ max has slipped from the best month of the last 90 days.
    public private(set) var vo2Drop: VO2MaxDrop?
    /// The last four weeks of VO₂ max fall beyond noise.
    public private(set) var vo2IsFalling: Bool = false
    public private(set) var userAge: Int?
    public private(set) var todayRouteCoordinates: [CLLocationCoordinate2D] = []
    public private(set) var isRefreshing: Bool = false

    // Yesterday's recovery snapshot — surfaced as the morning check-in card
    // at the top of the Today screen.
    public private(set) var yesterdayHRV: Double?
    public private(set) var yesterdayAvgHeartRate: Double?
    /// The day those two describe: "yesterday", or the weekday when the
    /// snapshot was synced on an earlier day. Nil hides them.
    public private(set) var yesterdayValuesDayName: String? = "yesterday"
    public private(set) var latestRestingHeartRate: Double?

    // Daily traffic light. Nil until there's enough HRV/RHR history to
    // trust a baseline — the card stays hidden rather than guessing.
    public private(set) var readiness: DailyReadiness?

    // Short series behind the Today cards' mini charts, all derived from
    // the cached snapshot (no extra HealthKit reads).
    /// Daily mean HRV (SDNN, ms) over the last week, days with data only.
    public private(set) var hrvTrend: [TrendPoint] = []
    /// Daily resting heart rate (bpm) over the last week, days with data only.
    public private(set) var restingHRTrend: [TrendPoint] = []
    /// The most recent VO₂ max readings, oldest first.
    public private(set) var vo2Trend: [TrendPoint] = []
    /// Kilometres run on each of the last seven days, today last; 0 on rest days.
    public private(set) var weekDistances: [TrendPoint] = []
    /// The snapshot's runs, for the screens Today's cards open.
    public private(set) var recentRuns: [RunRecord] = []


    public var weekTotalKm: Double { weekDistances.reduce(0) { $0 + $1.value } }

    @ObservationIgnored private let engine = PushTargetEngine()
    @ObservationIgnored private let readinessEngine = ReadinessEngine()
    /// The voice lines in the runner's unit, read each time.
    private var voice: VoiceCopy { VoiceCopy(units: .runner) }

    public init() {}

    /// Hydrate from the persisted `HealthDataCache` so the UI has something
    /// to render before the slow HealthKit reads return. No-op when no
    /// cache file exists yet (first launch).
    public func hydrateFromCache() async {
        guard let snapshot = await HealthDataCache.shared.load(),
              !snapshot.isEmpty
        else { return }
        lastSnapshot = (snapshot, false)
        pastMinimumDays = await RunLedger.shared.load().minimumDays
        applySnapshot(snapshot)
    }

    public func refresh() async {
        isRefreshing = true
        defer { isRefreshing = false }

        // A type the app reads since the runner last answered (sleep) gets
        // its switch once, before the read.
        if AppGroup.isRunnerSetUp { await HealthKitService.shared.requestNewReadTypesIfNeeded() }

        // Fire one parallel sync that writes the cache. Apply the result:
        // the fresh read, or the kept cache when the read couldn't be used.
        // Nil means neither is trustworthy; leave the screen as it is.
        let sync = await HealthKitService.shared.syncAll()
        // Deleted or signed out while the read ran: show and keep nothing.
        guard AppGroup.isRunnerSetUp, let snapshot = sync.snapshot else { return }
        if sync.isFresh { TrainingPlanStore.shared.advanceRunWalk(with: snapshot) }
        applySnapshot(snapshot)
        lastSnapshot = (snapshot, sync.isFresh)

        // Today's GPS route — kept out of the cache because it's bulky and
        // only consumed by this view. Re-pulled on every refresh.
        self.todayRouteCoordinates = (self.todayRun != nil)
            ? await HealthKitService.shared.fetchTodayRunRoute()
            : []

        await handOffDay(snapshot, isFresh: sync.isFresh)

        // On its own, so a slow forecast doesn't hold the refresh open.
        // Today follows it when it comes (`forecastChanged`).
        Task { await RunWeatherService.shared.refresh(inForeground: true) }
    }

    /// A new forecast, or none any more: the heat may change today's paces,
    /// so everything that shows the day follows. Not in the background,
    /// where `BackgroundRefreshService` does it from its own Health read,
    /// nor from another day's snapshot: becoming active refreshes both.
    public func forecastChanged() async {
        guard AppGroup.isRunnerSetUp, UIApplication.shared.applicationState != .background,
              let last = lastSnapshot,
              !last.isFresh || Calendar.current.isDateInToday(last.snapshot.lastSyncedAt)
        else { return }
        applySnapshot(last.snapshot)
        await handOffDay(last.snapshot, isFresh: last.isFresh)
    }

    /// When to run today, by the forecast. Nil without a fresh one, once
    /// the run is done, and on a day without a run.
    public var runWindow: RunWindow? {
        #if DEBUG
        if let previewWindow { return previewWindow }
        #endif
        guard let prescription, !prescription.isDone else { return nil }
        return prescription.window(in: RunWeatherService.shared.forecast, now: Date())
    }

    #if DEBUG
    @ObservationIgnored private var previewWindow: RunWindow?
    #endif

    /// Today's answer to "How do you feel?", nil until the runner answers.
    public private(set) var feeling: CheckInFeeling?

    /// The last snapshot the screen worked from, and whether it was a
    /// fresh read, so an answer can recompute the day without a new read.
    @ObservationIgnored private var lastSnapshot: (snapshot: HealthDataSnapshot, isFresh: Bool)?

    /// Saves the runner's answer (nil clears it) and works the day out
    /// again: readiness, the target, the prescription, the pushes, the
    /// widget and the watch all follow it.
    public func answer(_ feeling: CheckInFeeling?) async {
        CheckIn.save(feeling, in: AppGroup.sharedDefaults)
        self.feeling = feeling
        guard AppGroup.isRunnerSetUp, let last = lastSnapshot else { return }
        applySnapshot(last.snapshot)
        await handOffDay(last.snapshot, isFresh: last.isFresh)
    }

    /// The runner swaps today's run for ten easy minutes (`MinimumDay`), or
    /// takes that back. Everything that shows the day follows, as with
    /// `answer`.
    public func setMinimumDay(_ chosen: Bool) async {
        MinimumDay.save(chosen, in: AppGroup.sharedDefaults)
        guard AppGroup.isRunnerSetUp, let last = lastSnapshot else { return }
        applySnapshot(last.snapshot)
        await handOffDay(last.snapshot, isFresh: last.isFresh)
    }

    /// Works the day out again after the runner chose a plan or another
    /// week of it, so nothing shows the old one until the next refresh.
    public func planChanged() async {
        guard AppGroup.isRunnerSetUp, let last = lastSnapshot else { return }
        applySnapshot(last.snapshot)
        await handOffDay(last.snapshot, isFresh: last.isFresh)
    }

    /// Today is a ten-minute day by the runner's choice.
    public var isMinimumDay: Bool { prescription?.adjustment == .minimumByChoice }

    /// The days the run ledger holds as ten-minute ones.
    @ObservationIgnored private var pastMinimumDays: Set<Date> = []

    /// Every ten-minute day, today's as it stands now.
    public var minimumDays: Set<Date> {
        let today = Calendar.current.startOfDay(for: Date())
        return isMinimumDay ? pastMinimumDays.union([today]) : pastMinimumDays.subtracting([today])
    }

    /// Hands the worked-out day to the voice line, the widget, the ledger,
    /// the pushes and the watch. The widget and the ledger take only a
    /// fresh read's day.
    private func handOffDay(_ snapshot: HealthDataSnapshot, isFresh: Bool) async {
        // No run in Health yet: no target, so no voice line, widget day or
        // pushes. Clear any pushes left from an earlier day.
        guard let target else {
            NotificationScheduler.shared.clearToday()
            return
        }

        // Plan-aware voice and scheduling — the same reconciliation the
        // background refresh does, so foreground and background never
        // disagree about today. The in-memory plan is authoritative here;
        // only the background task re-reads disk.
        let plan = TrainingPlanStore.shared.activePlan
        let planStatus = plan.map {
            TrainingPlanReconciler().todayStatus(plan: $0, runs: snapshot.runs,
                                                 strengthWorkouts: snapshot.strengthWorkoutsOrEmpty)
        }
        let prescription = self.prescription

        let state = VoiceState(target: target, yesterday: yesterday, currentStreak: currentStreak,
                               planStatus: planStatus, prescription: prescription)
        let cannedCard = voice.todayCard(for: state)
        let cannedNotif = voice.notification(for: state)
        self.voiceLine = cannedCard
        self.voiceLineIsReworded = false
        self.notificationLine = cannedNotif

        // Try Apple Intelligence for a creative rewrite. Returns nil on
        // unsupported devices or when the model is busy — fall back silently.
        if let aiCard = await AppleIntelligenceCopy.shared.rewrite(cannedCard, kind: .todayCard) {
            self.voiceLine = aiCard
            self.voiceLineIsReworded = true
        }
        let notificationBody: String
        if let aiNotif = await AppleIntelligenceCopy.shared.rewrite(cannedNotif, kind: .notification) {
            self.notificationLine = aiNotif
            notificationBody = aiNotif
        } else {
            notificationBody = cannedNotif
        }
        // The runner answered or changed the day while the model was
        // writing: that change hands the day off itself.
        guard self.target?.computedAt == target.computedAt else { return }

        // Hand the day to the widget in one write, and have it redraw now
        // rather than at its next scheduled entry. Only a fresh read does:
        // the kept cache may predate today's run, and stamping it with
        // today's date would pass it off as current.
        if isFresh {
            let day = WidgetCache(target: target, voiceLine: self.voiceLine,
                                  runCompletedToday: todayRun != nil, planStatus: planStatus,
                                  prescription: prescription, readiness: readiness, units: .runner)
            if day.save(to: AppGroup.sharedDefaults) {
                WidgetCenter.shared.reloadAllTimelines()
                if let prescription {
                    WatchDaySender.shared.send(WatchDay(
                        prescription: prescription, plan: plan,
                        strengthDone: planStatus?.isStrengthCompleted ?? false,
                        voiceLine: self.voiceLine, readiness: readiness, units: .runner,
                        now: target.computedAt))
                }
            }
            pastMinimumDays = await RunLedger.shared.record(
                prescription: prescription,
                asked: todayRun == nil ? nil : DayPrescription.beforeTodaysRuns(
                    snapshot: snapshot, planStatus: planStatus, plan: plan, readiness: readiness,
                    heat: prescription?.heat,
                    minimumChosen: MinimumDay.isChosen(in: AppGroup.sharedDefaults, now: target.computedAt),
                    hasRunBefore: true, units: .runner, now: target.computedAt),
                readiness: readiness?.level,
                feeling: readiness?.feeling, runs: snapshot.runs, now: target.computedAt).minimumDays
        }

        // Schedule today's notifications using the (possibly AI-rewritten) body.
        NotificationScheduler.shared.scheduleDailyPushes(
            target: target,
            yesterday: yesterday,
            currentStreak: currentStreak,
            runs: snapshot.runs,
            plan: plan,
            planStatus: planStatus,
            prescription: prescription,
            leadReason: DayReasoning.pushLead(reasons),
            overrideBody: notificationBody
        )
        await WatchWorkoutScheduler.shared.sync(prescription: prescription)
        // On its own: the model can take a while.
        Task { await reviewTodaysRun() }
        await BestEffortService.shared.update(runs: snapshot.runs)
    }

    /// The coach's note on today's run, first in the app's own words, then
    /// in Apple Intelligence's where there are any.
    func reviewTodaysRun() async {
        guard let run = todayRun, let note = await RunReviewService.shared.note(for: run) else {
            todayNote = nil
            return
        }
        guard todayRun?.id == run.id else { return }
        todayNote = note
        guard UIApplication.shared.applicationState != .background else { return }
        await RunReviewService.shared.markSeen(run, verdict: note.verdict)
        if let reworded = await RunReviewService.shared.reworded(note, for: run),
           todayRun?.id == run.id, todayNote == note {
            todayNote = reworded
        }
    }

    /// Recompute every derived property from a cached or freshly-synced
    /// snapshot. Shared by `hydrateFromCache` and `refresh`.
    private func applySnapshot(_ snapshot: HealthDataSnapshot) {
        let runs = snapshot.runs
        let vo2 = snapshot.vo2Max
        let rhr = snapshot.restingHR
        let now = Date()

        // Readiness first — its verdict feeds the target computation (red
        // caps the day, yellow holds the baseline).
        self.feeling = CheckIn.todayFeeling(in: AppGroup.sharedDefaults, now: now)
        self.readiness = readinessEngine.compute(
            ReadinessEngine.Inputs(today: now, hrv: snapshot.hrv, restingHeartRate: rhr, sleep: snapshot.sleepOrEmpty,
                                  feeling: CheckIn.todayFeeling(in: AppGroup.sharedDefaults, now: now))
        )

        let inputs = PushTargetEngine.Inputs(
            today: now,
            runs: runs,
            vo2Max: vo2,
            restingHeartRate: rhr,
            readiness: self.readiness?.level,
            lastRunBeforeToday: snapshot.lastRunBeforeToday
        )
        let defaults = AppGroup.sharedDefaults
        if !runs.isEmpty { defaults?.set(true, forKey: AppGroup.Keys.hasSeenRun) }
        let plan = TrainingPlanStore.shared.activePlan
        // A run and walk plan is for someone who may never have run: its
        // sessions don't wait for a first run in Health.
        let hasRunBefore = defaults?.bool(forKey: AppGroup.Keys.hasSeenRun) ?? false
        let computed = engine.target(inputs, hasRunBefore: hasRunBefore || plan?.runWalk != nil)
        self.target = computed
        self.needsFirstRun = computed == nil
        let planStatus = plan.map {
            TrainingPlanReconciler().todayStatus(plan: $0, runs: runs,
                                                 strengthWorkouts: snapshot.strengthWorkoutsOrEmpty,
                                                 today: now)
        }
        self.strengthDoneToday = planStatus?.isStrengthCompleted ?? false
        self.onlyRestSinceLastRun = planStatus?.onlyRestSinceLastRun ?? false
        self.prescription = DayPrescription.make(
            planStatus: planStatus,
            readiness: self.readiness?.level,
            target: computed,
            easyPace: plan.flatMap { DayPrescription.easyPaceBand(in: $0, today: now) },
            longestRunTodayMeters: DayPrescription.longestRun(on: now, in: runs),
            singleRunCapMeters: SingleRunCap.capMeters(runs: runs, today: now),
            unwell: self.readiness?.feeling == .unwell,
            daysOff: TrainingBreak.daysOff(runs: runs, lastRunBeforeToday: snapshot.lastRunBeforeToday, today: now),
            minimumChosen: MinimumDay.isChosen(in: defaults, now: now),
            longestRunTodaySeconds: DayPrescription.longestRunSeconds(on: now, in: runs),
            units: .runner
        )?.eased(for: RunWeatherService.shared.forecast, now: now)
        self.yesterday = mostRecentRunBefore(today: now, in: runs)
        self.lastRunDate = self.yesterday?.startDate ?? snapshot.lastRunBeforeToday
        self.trainingBreak = self.readiness?.feeling == .unwell
            ? nil : TrainingBreak(days: computed?.daysSinceLastRun)
        let run = mostRecentRunOn(day: now, in: runs)
        if run?.id != self.todayRun?.id { self.todayNote = nil }
        self.todayRun = run
        self.reasons = prescription.map {
            DayReasoning.reasons(
                for: $0, readiness: self.readiness, target: computed, plan: plan,
                yesterdayMeters: Calendar.current.date(byAdding: .day, value: -1, to: now)
                    .map { DayPrescription.longestRun(on: $0, in: runs) } ?? 0,
                daysOff: TrainingBreak.daysOff(runs: runs, lastRunBeforeToday: snapshot.lastRunBeforeToday, today: now),
                now: now, units: .runner)
        } ?? []
        self.currentVO2Max = vo2.last?.value
        self.currentStreak = RunStreak.current(runs: runs, today: now)
        self.userAge = snapshot.userAge ?? HealthKitService.shared.userAge()
        self.updateVO2Standing(sex: snapshot.userSex)
        self.vo2Drop = VO2MaxDrop.find(in: vo2)
        if case .declining? = engine.vo2MaxTrend(vo2, asOf: now) { self.vo2IsFalling = true } else { self.vo2IsFalling = false }
        // The snapshot's "yesterday" is the day before its sync: name that
        // day, or hide the values once they're too old to matter.
        let dayName = snapshot.yesterdayValuesDayName(now: now)
        self.yesterdayValuesDayName = dayName
        self.yesterdayHRV = dayName == nil ? nil : snapshot.yesterdayHRV
        self.yesterdayAvgHeartRate = dayName == nil ? nil : snapshot.yesterdayAvgHeartRate
        self.latestRestingHeartRate = snapshot.latestRestingHeartRate

        self.hrvTrend = Self.dailyMeans(snapshot.hrv.map { ($0.date, $0.sdnnMs) }, days: 7, now: now)
        self.restingHRTrend = Self.dailyMeans(rhr.map { ($0.date, $0.bpm) }, days: 7, now: now)
        self.vo2Trend = vo2
            .sorted { $0.date < $1.date }
            .suffix(12)
            .map { TrendPoint(date: $0.date, value: $0.value) }
        self.weekDistances = Self.dailyDistances(runs, days: 7, now: now)
        self.recentRuns = runs
    }

    /// Works the standing out again from the sex in Health, else the one
    /// the runner picked on the VO₂ max screen.
    func updateVO2Standing(sex: ReferenceSex?) {
        vo2Standing = VO2MaxStanding(value: currentVO2Max, age: userAge,
                                     sex: sex ?? .saved(in: AppGroup.sharedDefaults))
    }

    /// Mean value per calendar day over the last `days` days (today
    /// included), oldest first. Days without samples are left out.
    private static func dailyMeans(_ samples: [(Date, Double)], days: Int, now: Date) -> [TrendPoint] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        guard let first = cal.date(byAdding: .day, value: -(days - 1), to: today) else { return [] }
        let byDay = Dictionary(grouping: samples.filter { $0.0 >= first }) { cal.startOfDay(for: $0.0) }
        return byDay
            .map { day, values in
                TrendPoint(date: day, value: values.map { $0.1 }.reduce(0, +) / Double(values.count))
            }
            .sorted { $0.date < $1.date }
    }

    /// Total kilometres per calendar day for the last `days` days (today
    /// included), oldest first, with 0 for days without a run.
    private static func dailyDistances(_ runs: [RunRecord], days: Int, now: Date) -> [TrendPoint] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        return (0..<days).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            let km = runs
                .filter { cal.isDate($0.startDate, inSameDayAs: day) }
                .reduce(0) { $0 + $1.distanceKm }
            return TrendPoint(date: day, value: km)
        }
    }

    private func mostRecentRunBefore(today: Date, in runs: [RunRecord]) -> RunRecord? {
        let cal = Calendar.current
        let startOfToday = cal.startOfDay(for: today)
        return runs
            .filter { $0.startDate < startOfToday }
            .max(by: { $0.startDate < $1.startDate })
    }

    /// Most recent run that started on the given calendar day (or nil).
    /// If the user did multiple runs today, returns the longest one — that's what
    /// the user is most likely thinking about when they open the app.
    private func mostRecentRunOn(day: Date, in runs: [RunRecord]) -> RunRecord? {
        let cal = Calendar.current
        return runs
            .filter { cal.isDate($0.startDate, inSameDayAs: day) }
            .max(by: { $0.distanceMeters < $1.distanceMeters })
    }

    #if DEBUG
    /// Factory for SwiftUI previews. Populates the view-model with sample
    /// state so the Today screen renders meaningful content in the canvas
    /// without hitting HealthKit or the push-target engine.
    static func preview(
        target: RunTarget? = .sample,
        voiceLine: String = "Easy 6K. Keep the pace conversational.",
        yesterday: RunRecord? = .sample,
        todayRun: RunRecord? = nil,
        vo2Max: Double? = 49.2,
        streak: Int = 3,
        age: Int? = 33,
        hrv: Double? = 62,
        avgHR: Double? = 68,
        yesterdayDayName: String? = "yesterday",
        restingHR: Double? = 51,
        readiness: DailyReadiness? = .sample,
        trends: Bool = true,
        needsFirstRun: Bool = false,
        daysOff: Int? = nil,
        sex: ReferenceSex? = .male,
        vo2Drop: VO2MaxDrop? = nil,
        minimumChosen: Bool = false,
        shortDays: Int = 0,
        planStatus: PlanDayStatus? = nil,
        window: RunWindow? = nil,
        todayNote: CoachNote? = nil
    ) -> TodayViewModel {
        let vm = TodayViewModel()
        vm.previewWindow = window
        vm.prescription = DayPrescription.make(
            planStatus: planStatus, readiness: readiness?.level, target: target, easyPace: nil,
            longestRunTodayMeters: todayRun?.distanceMeters ?? 0,
            minimumChosen: minimumChosen, longestRunTodaySeconds: todayRun?.durationSeconds ?? 0)
        vm.reasons = vm.prescription.map {
            DayReasoning.reasons(for: $0, readiness: readiness, target: target, plan: nil, now: Date(), units: .runner)
        } ?? []
        vm.todayNote = todayNote
        vm.pastMinimumDays = Set((1..<max(1, shortDays)).compactMap {
            Calendar.current.date(byAdding: .day, value: -$0, to: Calendar.current.startOfDay(for: Date()))
        })
        vm.target = target
        vm.needsFirstRun = needsFirstRun
        vm.voiceLine = voiceLine
        vm.yesterday = yesterday
        vm.todayRun = todayRun
        vm.currentVO2Max = vo2Max
        vm.currentStreak = streak
        vm.userAge = age
        vm.updateVO2Standing(sex: sex)
        vm.vo2Drop = vo2Drop
        vm.lastRunDate = yesterday?.startDate
        if let daysOff {
            vm.trainingBreak = TrainingBreak(days: daysOff)
            vm.yesterday = nil
            vm.lastRunDate = Calendar.current.date(byAdding: .day, value: -daysOff, to: Date())
        }
        vm.yesterdayHRV = hrv
        vm.yesterdayAvgHeartRate = avgHR
        vm.yesterdayValuesDayName = yesterdayDayName
        vm.latestRestingHeartRate = restingHR
        vm.readiness = readiness
        if trends {
            let cal = Calendar.current
            let today = cal.startOfDay(for: Date())
            func series(_ values: [Double]) -> [TrendPoint] {
                values.enumerated().compactMap { index, value in
                    cal.date(byAdding: .day, value: index - values.count + 1, to: today)
                        .map { TrendPoint(date: $0, value: value) }
                }
            }
            vm.hrvTrend = series([55, 58, 54, 61, 59, 63, 62])
            vm.restingHRTrend = series([54, 53, 53, 52, 52, 51, 51])
            vm.vo2Trend = series([47.9, 48.2, 48.1, 48.6, 48.8, 49.0, 49.2])
            vm.weekDistances = series(daysOff == nil ? [6.1, 0, 8.4, 0, 5.2, 12.3, todayRun?.distanceKm ?? 0]
                                                     : [0, 0, 0, 0, 0, 0, 0])
            vm.recentRuns = daysOff == nil ? RunRecord.samples + [todayRun].compactMap { $0 } : []
        }
        return vm
    }
    #endif
}

/// One point of a Today mini chart: a calendar day (or reading date) and
/// its value.
public struct TrendPoint: Identifiable, Equatable, Sendable {
    public let date: Date
    public let value: Double
    public var id: Date { date }
}
