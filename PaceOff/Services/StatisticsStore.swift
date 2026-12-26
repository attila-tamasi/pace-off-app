// StatisticsStore.swift
// What the iPad's Statistics and Runs screens show: every run Health holds,
// the Health readings behind the fitness cards, and the numbers worked out
// from them for the chosen range (`RunStatistics`).

import Foundation
import Observation

/// Everything the Statistics screen draws for one range.
struct StatisticsReport: Equatable, Sendable {
    let runs: RunStatistics
    let vo2Max: [StatisticsPoint]
    let restingHeartRate: [StatisticsPoint]
    let hrv: [StatisticsPoint]
    /// The moment it was worked out for; its charts end here.
    let today: Date
}

@MainActor
@Observable
final class StatisticsStore {

    /// Every run Health holds, oldest first.
    private(set) var runs: [RunRecord] = []
    private(set) var report: StatisticsReport?
    /// False until the first Health read is back, so no empty state shows
    /// while one is still running.
    private(set) var hasLoaded = false

    var range: StatisticsRange = .threeMonths {
        didSet { if range != oldValue { workOut() } }
    }

    @ObservationIgnored private var readings = Readings()
    @ObservationIgnored private var working: Task<Void, Never>?
    @ObservationIgnored private var isRefreshing = false

    private struct Readings: Sendable {
        var vo2Max: [VO2MaxSnapshot] = []
        var restingHeartRate: [RestingHeartRateSnapshot] = []
        var hrv: [HRVSnapshot] = []
    }

    /// The fitness readings go back this far; the runs have no limit.
    private static let readingsDaysBack = 3_650

    init() {}

    #if DEBUG
    /// Previews: a runner's history without Health.
    init(runs: [RunRecord], vo2Max: [VO2MaxSnapshot], restingHeartRate: [RestingHeartRateSnapshot],
         hrv: [HRVSnapshot], range: StatisticsRange = .threeMonths) {
        self.runs = runs
        self.range = range
        readings = Readings(vo2Max: vo2Max, restingHeartRate: restingHeartRate, hrv: hrv)
        hasLoaded = true
        report = Self.report(runs: runs, readings: readings, range: range, today: Date())
    }
    #endif

    /// Paints from the cached snapshot on a cold launch, then reads the
    /// whole history, then brings the cache and the best efforts up to date
    /// for run detail and Profile. An empty or failed read never replaces
    /// what's on screen: it's more likely a locked store than data gone.
    func refresh() async {
        guard !isRefreshing, AppGroup.isRunnerSetUp else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        if runs.isEmpty, let cached = await HealthDataCache.shared.load(), !cached.runs.isEmpty {
            runs = cached.runs
            readings = Readings(vo2Max: cached.vo2Max, restingHeartRate: cached.restingHR, hrv: cached.hrv)
            workOut()
        }

        let health = HealthKitService.shared
        await health.requestNewReadTypesIfNeeded()
        async let history = health.fetchRunHistory()
        async let vo2Max = health.fetchVO2Max(daysBack: Self.readingsDaysBack)
        async let resting = health.fetchRestingHeartRate(daysBack: Self.readingsDaysBack)
        async let hrv = health.fetchHRVSeries(daysBack: Self.readingsDaysBack)
        let fresh = await Readings(vo2Max: vo2Max, restingHeartRate: resting, hrv: hrv)
        if let history = await history, !history.isEmpty { runs = history }
        if !fresh.vo2Max.isEmpty { readings.vo2Max = fresh.vo2Max }
        if !fresh.restingHeartRate.isEmpty { readings.restingHeartRate = fresh.restingHeartRate }
        if !fresh.hrv.isEmpty { readings.hrv = fresh.hrv }
        workOut()
        await working?.value
        hasLoaded = true

        if let snapshot = await health.syncAll().snapshot {
            await BestEffortService.shared.update(runs: snapshot.runs)
        }
    }

    /// Works the report out off the main actor: ten years of heart
    /// readings are too many to group while a finger is on the picker.
    private func workOut() {
        working?.cancel()
        let runs = runs, readings = readings, range = range
        working = Task {
            let report = await Task.detached(priority: .userInitiated) {
                Self.report(runs: runs, readings: readings, range: range, today: Date())
            }.value
            if !Task.isCancelled { self.report = report }
        }
    }

    nonisolated private static func report(runs: [RunRecord], readings: Readings, range: StatisticsRange,
                                           today: Date) -> StatisticsReport {
        let statistics = RunStatistics(runs: runs, range: range, today: today)
        func means(_ samples: [(date: Date, value: Double)]) -> [StatisticsPoint] {
            RunStatistics.means(samples, range: range, start: statistics.start, today: today)
        }
        return StatisticsReport(
            runs: statistics,
            vo2Max: means(readings.vo2Max.map { (date: $0.date, value: $0.value) }),
            restingHeartRate: means(readings.restingHeartRate.map { (date: $0.date, value: $0.bpm) }),
            hrv: means(readings.hrv.map { (date: $0.date, value: $0.sdnnMs) }),
            today: today
        )
    }
}
