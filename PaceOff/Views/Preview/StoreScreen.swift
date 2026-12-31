// StoreScreen.swift
// The app's real screens with a sample runner's data, for the App Store
// screenshots (`.github/workflows/store-screenshots.yml`): launching with
// `-storeScreen today` shows that one instead of the app. The day, the
// readiness verdict, the plan and the coach's note come from the same
// engines as in the app; only the Health readings behind them are made up.
//
// It writes the sample runner's data where the app keeps the real one, so
// use it on a simulator only.

#if DEBUG
import SwiftUI
import CoreLocation

struct StoreScreen: View {

    enum Name: String {
        case today, rest, plan, coach, fitness, start
        case statistics, runs, trends
    }

    let name: Name

    static var requested: StoreScreen? {
        UserDefaults.standard.string(forKey: "storeScreen").flatMap(Name.init(rawValue:)).map { StoreScreen(name: $0) }
    }

    @State private var today = TodayViewModel()
    @State private var profile = ProfileStore()
    @State private var padStore: StatisticsStore?
    @State private var reviewed: RunRecord?
    @State private var navigation = AppNavigation()
    @State private var isReady = false
    @SceneStorage("pad.tab") private var padTab: PadNavigation.Tab = .statistics
    @SceneStorage("pad.range") private var padRange: StatisticsRange = .threeMonths

    var body: some View {
        Group {
            if isReady { screen } else { Color.clear }
        }
        .environment(today)
        .environment(profile)
        .environment(navigation)
        .task {
            await prepare()
            isReady = true
        }
    }

    @ViewBuilder
    private var screen: some View {
        switch name {
        case .today: tabs(.today) { TodayView() }
        case .rest: tabs(.today) { TodayView().pushing { ReadinessDetailView() } }
        case .plan, .start: tabs(.plan) { PlanTabView() }
        case .coach:
            tabs(.history) {
                HistoryView().pushing { if let reviewed { RunDetailView(run: reviewed) } }
            }
        case .fitness: tabs(.today) { TodayView().pushing { VO2MaxDetailView() } }
        case .statistics, .runs:
            if let padStore { PadRootView(store: padStore) }
        case .trends:
            if let padStore { PadRootView(store: padStore).defaultScrollAnchor(.bottom) }
        }
    }

    /// `RootView`'s tabs, with `content` in the selected one.
    private func tabs(_ selected: AppNavigation.Tab, @ViewBuilder content: () -> some View) -> some View {
        let shown = content()
        return TabView(selection: .constant(selected)) {
            Tab("Today", systemImage: "figure.run", value: AppNavigation.Tab.today) {
                NavigationStack { shown }
            }
            Tab("History", systemImage: "clock.arrow.circlepath", value: AppNavigation.Tab.history) {
                NavigationStack { shown }
            }
            Tab("Trends", systemImage: "chart.line.uptrend.xyaxis", value: AppNavigation.Tab.trends) {
                NavigationStack { shown }
            }
            Tab("Plan", systemImage: "list.bullet.rectangle.portrait", value: AppNavigation.Tab.plan) {
                NavigationStack { shown }
            }
        }
    }

    // MARK: - The sample runner

    private func prepare() async {
        let now = Date()
        let defaults = AppGroup.sharedDefaults
        defaults?.set(DistanceUnit.kilometers.rawValue, forKey: AppGroup.Keys.distanceUnit)

        if [.statistics, .runs, .trends].contains(name) {
            // Not set up, so the iPad's screens never ask for Health.
            defaults?.set(false, forKey: AppGroup.Keys.onboardingComplete)
            await HealthDataCache.shared.save(StoreRunner.snapshot(runs: [], tired: false, now: now))
            let store = StatisticsStore.preview
            if let last = store.runs.last {
                HealthKitService.shared.sampleRecording = StoreRunner.recording(of: last)
            }
            padTab = name == .runs ? .runs : .statistics
            padRange = .year
            profile.previewLoad(profile: StoreRunner.profile(raceDay: nil), photo: nil)
            padStore = store
            return
        }

        defaults?.set(true, forKey: AppGroup.Keys.onboardingComplete)
        if name == .start {
            TrainingPlanStore.shared.clear()
            await HealthDataCache.shared.save(HealthDataSnapshot(userAge: StoreRunner.age))
            profile.previewLoad(profile: StoreRunner.profile(raceDay: nil), photo: nil)
            return
        }

        let plan = StoreRunner.plan(now: now)
        let runs = StoreRunner.runs(plan: plan, now: now)
        TrainingPlanStore.shared.setActive(plan)
        profile.previewLoad(profile: StoreRunner.profile(raceDay: StoreRunner.raceDay(of: plan)), photo: nil)
        await HealthDataCache.shared.save(StoreRunner.snapshot(runs: runs, tired: name == .rest, now: now))
        if let run = runs.last(where: { plan.todayDay(today: $0.startDate)?.workout.kind == .easy }) {
            reviewed = run
            HealthKitService.shared.sampleRecording = StoreRunner.recording(of: run)
            await StoreRunner.fileInLedger(run, plan: plan)
        }
        await today.hydrateFromCache()
        // The voice line comes with the hand-off to the widget and pushes.
        Task { await today.planChanged() }
    }
}

private extension View {
    /// This screen with another one already pushed on it.
    func pushing(@ViewBuilder _ detail: @escaping () -> some View) -> some View {
        navigationDestination(isPresented: .constant(true), destination: detail)
    }
}

// MARK: - The recorded run

/// What Health would hold for one run: its route, heart rate and extras.
struct RunRecording {
    let run: RunRecord
    let locations: [CLLocation]
    let heartRate: [(date: Date, bpm: Double)]
    let extras: WorkoutExtras
}

// MARK: - The runner

/// A runner in the seventh week of a half-marathon plan, who has done every
/// session so far.
@MainActor
private enum StoreRunner {

    static let age = 34
    private static let vo2Max = 47.6
    private static var calendar: Calendar { .current }

    static func profile(raceDay: Date?) -> UserProfile {
        UserProfile(displayName: "Alex Runner",
                    birthday: calendar.date(byAdding: .year, value: -age, to: Date()),
                    goal: .halfMarathon,
                    personalBest: PersonalBest(durationSeconds: 6_312, year: 2025, distance: .halfMarathon),
                    goalDate: raceDay)
    }

    /// The plan whose session today is a hard one, its race on a Sunday
    /// when that's possible.
    static func plan(now: Date) -> TrainingPlan {
        let days: [Weekday] = [.sunday, .saturday, .monday, .tuesday, .wednesday, .thursday, .friday]
        let plans = days.map { longRunDay in
            var race = calendar.date(byAdding: .day, value: 37, to: calendar.startOfDay(for: now))!
            while Weekday(date: race) != longRunDay { race = calendar.date(byAdding: .day, value: 1, to: race)! }
            return TrainingPlanGenerator().generate(TrainingPlanInputs(
                goal: .halfMarathon, tier: .medium, longRunDay: longRunDay, vo2Max: vo2Max, goalDate: race,
                recentLongestRunMeters: 13_000, today: calendar.date(byAdding: .day, value: -83, to: race)!))
        }
        return plans.first { $0.todayDay(today: now)?.workout.kind == .threshold } ?? plans[0]
    }

    static func raceDay(of plan: TrainingPlan) -> Date? {
        plan.startDate.flatMap { calendar.date(byAdding: .day, value: plan.weekCount * 7 - 1, to: $0) }
    }

    /// Ninety days of runs, oldest first: the plan's own sessions, and four
    /// easy runs a week before it.
    static func runs(plan: TrainingPlan, now: Date) -> [RunRecord] {
        (1..<90).reversed().compactMap { daysAgo -> RunRecord? in
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now))!
            let start = calendar.date(bySettingHour: 7, minute: 4 + daysAgo % 9, second: 0, of: day)!
            let wobble = sin(Double(daysAgo) * 1.7)
            if let workout = plan.todayDay(today: day)?.workout {
                guard workout.kind != .rest else {
                    // Yesterday's rest day had a short jog, so Today opens
                    // on a streak.
                    return daysAgo == 1 ? run(start: start, meters: 4_020, pace: 342, heartRate: 128) : nil
                }
                let middle = (workout.paceMinSecPerKm + workout.paceMaxSecPerKm) / 2
                let pace = workout.kind.isQuality ? middle + 32 : middle + 4 * wobble
                return run(start: start, meters: workout.distanceMeters + 40 + 30 * wobble, pace: pace,
                           heartRate: workout.kind.isQuality ? 158 : 137 + 3 * wobble)
            }
            guard [1, 3, 5, 6].contains(Weekday(date: day).rawValue) else { return nil }
            let isLong = Weekday(date: day) == .sunday
            return run(start: start, meters: (isLong ? 11_500 : 6_800) + 400 * wobble, pace: 358 + 5 * wobble,
                       heartRate: 141 + 3 * wobble)
        }
    }

    private static func run(start: Date, meters: Double, pace: Double, heartRate: Double) -> RunRecord {
        let seconds = meters / 1_000 * pace
        return RunRecord(startDate: start, endDate: start.addingTimeInterval(seconds),
                         distanceMeters: meters, durationSeconds: seconds, activeEnergyKcal: meters / 1_000 * 71,
                         averageHeartRate: heartRate, averagePace: pace, averagePowerWatts: 243,
                         averageStrideLengthMeters: 1.08, averageVerticalOscillationCm: 8.3,
                         averageGroundContactMs: 241, averageCadenceSpm: 171)
    }

    /// The Health readings around those runs. `tired` is a morning after a
    /// short night, with the heart signals off their baseline too.
    static func snapshot(runs: [RunRecord], tired: Bool, now: Date) -> HealthDataSnapshot {
        func morning(_ daysAgo: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now))!
            return calendar.date(bySettingHour: 6, minute: 30, second: 0, of: day)!
        }
        let hrv = (0..<35).reversed().map { daysAgo in
            HRVSnapshot(date: morning(daysAgo),
                        sdnnMs: daysAgo == 0 ? (tired ? 46 : 66) : 62 + 4 * sin(Double(daysAgo) * 2.1))
        }
        let resting = (0..<14).reversed().map { daysAgo in
            RestingHeartRateSnapshot(date: morning(daysAgo),
                                     bpm: daysAgo == 0 ? (tired ? 57 : 50) : 51 + sin(Double(daysAgo) * 1.3))
        }
        let sleep = (0..<16).reversed().map { daysAgo in
            SleepNight(night: calendar.startOfDay(for: morning(daysAgo)),
                       asleepSeconds: 3_600 * (daysAgo == 0 ? (tired ? 5.4 : 7.8) : 7.5 + 0.4 * sin(Double(daysAgo))))
        }
        let vo2 = (0..<52).reversed().map { weeksAgo -> VO2MaxSnapshot in
            let wobble = weeksAgo == 0 ? 0 : 0.08 * sin(Double(weeksAgo) * 1.9)
            return VO2MaxSnapshot(date: morning(weeksAgo * 7), value: vo2Max - 0.14 * Double(weeksAgo) + wobble)
        }
        var snapshot = HealthDataSnapshot(
            lastSyncedAt: now, runs: runs, vo2Max: vo2, restingHR: resting, hrv: hrv, sleep: sleep,
            yesterdayHRV: 63, yesterdayAvgHeartRate: 67, latestRestingHeartRate: tired ? 57 : 50, userAge: age)
        snapshot.userSex = .male
        snapshot.maxHeartRate = 187
        snapshot.lastRunBeforeToday = runs.last?.startDate
        return snapshot
    }

    /// The day `run` belongs to, as the app would have kept it that morning.
    static func fileInLedger(_ run: RunRecord, plan: TrainingPlan) async {
        let morning = run.startDate.addingTimeInterval(-3_600)
        let status = TrainingPlanReconciler().todayStatus(plan: plan, runs: [], today: morning)
        let day = DayPrescription.make(planStatus: status, readiness: .green, target: nil,
                                       easyPace: DayPrescription.easyPaceBand(in: plan, today: morning))
        await RunLedger.shared.record(prescription: day, readiness: .green, runs: [], now: morning)
    }

    // MARK: Route

    /// The drive around Central Park, clockwise from Columbus Circle.
    private static let loop: [(Double, Double)] = [
        (40.7694, -73.9790), (40.7722, -73.9778), (40.7762, -73.9748), (40.7806, -73.9716), (40.7848, -73.9688),
        (40.7890, -73.9652), (40.7930, -73.9622), (40.7964, -73.9594), (40.7986, -73.9562), (40.7978, -73.9530),
        (40.7946, -73.9524), (40.7905, -73.9550), (40.7862, -73.9578), (40.7820, -73.9612), (40.7782, -73.9648),
        (40.7742, -73.9676), (40.7704, -73.9702), (40.7680, -73.9730), (40.7676, -73.9764)
    ]

    /// `run` recorded along the loop, a point every three seconds, a little
    /// quicker and harder toward the end.
    static func recording(of run: RunRecord) -> RunRecording {
        let track = smoothed(loop)
        var lengths = [0.0]
        for (a, b) in zip(track, track.dropFirst()) { lengths.append(lengths.last! + b.distance(from: a)) }
        let lap = lengths.last!
        let seconds = run.durationSeconds

        var locations: [CLLocation] = []
        for second in stride(from: 0, through: seconds, by: 3) {
            let part = second / seconds
            // Eases in and speeds up; still covers the whole distance.
            let covered = run.distanceMeters * (part - 0.012 * sin(2 * .pi * part) - 0.004 * sin(6 * .pi * part))
            let along = covered.truncatingRemainder(dividingBy: lap)
            let next = lengths.firstIndex { $0 > along } ?? lengths.count - 1
            let (from, to) = (track[next - 1].coordinate, track[next].coordinate)
            let share = (along - lengths[next - 1]) / (lengths[next] - lengths[next - 1])
            locations.append(CLLocation(
                coordinate: CLLocationCoordinate2D(latitude: from.latitude + (to.latitude - from.latitude) * share,
                                                   longitude: from.longitude + (to.longitude - from.longitude) * share),
                altitude: 24 + 9 * sin(2 * .pi * along / lap) + 5 * sin(8 * .pi * along / lap),
                horizontalAccuracy: 4, verticalAccuracy: 3,
                timestamp: run.startDate.addingTimeInterval(second)))
        }
        let average = run.averageHeartRate ?? 140
        let heartRate = stride(from: 0, through: seconds, by: 5).map { second -> (date: Date, bpm: Double) in
            let warmingUp = 26 * exp(-second / 150)
            let drift = 12 * second / seconds - 5
            return (date: run.startDate.addingTimeInterval(second),
                    bpm: average - warmingUp + drift + 2 * sin(second / 47))
        }
        return RunRecording(run: run, locations: locations, heartRate: heartRate,
                            extras: WorkoutExtras(indoor: false, temperatureCelsius: 11, humidityPercent: 62,
                                                  steps: (seconds / 60 * 171).rounded()))
    }

    /// A closed Catmull-Rom curve through `points`.
    private static func smoothed(_ points: [(Double, Double)]) -> [CLLocation] {
        let count = points.count
        func curve(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ t: Double) -> Double {
            let linear = (c - a) * t
            let square = (2 * a - 5 * b + 4 * c - d) * t * t
            let cube = (3 * b - a - 3 * c + d) * t * t * t
            return b + 0.5 * (linear + square + cube)
        }
        var curved: [CLLocation] = []
        for index in 0..<count {
            let (a, b) = (points[(index + count - 1) % count], points[index])
            let (c, d) = (points[(index + 1) % count], points[(index + 2) % count])
            for step in 0..<20 {
                let t = Double(step) / 20
                curved.append(CLLocation(latitude: curve(a.0, b.0, c.0, d.0, t),
                                         longitude: curve(a.1, b.1, c.1, d.1, t)))
            }
        }
        curved.append(curved[0])
        return curved
    }
}
#endif
