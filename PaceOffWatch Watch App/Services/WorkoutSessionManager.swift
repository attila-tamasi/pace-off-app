// WorkoutSessionManager.swift
// Records a run on the watch: an HKWorkoutSession with its live builder and
// the GPS route, from Start to the saved workout. PRD §6.3. The views draw
// `metrics` and `guide`; the steps and the pace verdict come from
// `RunGuide`.

import CoreLocation
import Foundation
@preconcurrency import HealthKit
import Observation
import WatchKit

/// What the run screens show, as of the last sensor reading.
struct RunMetrics: Equatable {
    var distanceMeters: Double = 0
    /// Over the last half minute (`RollingPace`).
    var paceSecPerKm: Double?
    var heartRate: Double?
    var averageHeartRate: Double?
    var powerWatts: Double?
    var strideMeters: Double?
    var cadenceSpm: Double?
}

@MainActor
@Observable
final class WorkoutSessionManager: NSObject {

    static let shared = WorkoutSessionManager()

    enum Phase: Equatable {
        case idle
        case starting
        case running
        case paused
        case saving
        /// The run just ended, and whether Health took it.
        case finished(RunRecord, isSaved: Bool)
    }

    /// Why a run couldn't start, shown on Today.
    enum Problem: Equatable {
        case healthAccess
        case couldNotStart
    }

    private(set) var phase: Phase = .idle
    private(set) var problem: Problem?
    private(set) var metrics = RunMetrics()
    private(set) var guide = RunGuide(steps: [])

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private let locationManager = CLLocationManager()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var routeBuilder: HKWorkoutRouteBuilder?
    @ObservationIgnored private var hasRoute = false
    @ObservationIgnored private var rollingPace = RollingPace()
    /// The position the wrist was last tapped for.
    @ObservationIgnored private var announced: RunGuide.Position?
    /// Checks the steps each second on a run by time: Health's readings
    /// come too rarely to tap the wrist when a one-minute run ends.
    @ObservationIgnored private var stepClock: Task<Void, Never>?
    @ObservationIgnored private var locationAnswer: CheckedContinuation<Void, Never>?

    private static let bpm = HKUnit.count().unitDivided(by: .minute())

    private override init() {
        super.init()
        locationManager.delegate = self
    }

    /// Running time at `date`, pauses left out.
    func elapsedSeconds(at date: Date) -> TimeInterval {
        builder?.elapsedTime(at: date) ?? 0
    }

    // MARK: - Starting

    /// Asks for what it needs the first time, then starts. Without
    /// location the run still counts, only its route is missing.
    func start(day: WatchDay?) async {
        guard phase == .idle else { return }
        phase = .starting
        problem = nil
        guard await requestHealthAccess() else {
            phase = .idle
            problem = .healthAccess
            return
        }
        await requestLocationAccess()

        do {
            let session = try HKWorkoutSession(healthStore: store, configuration: Self.configuration)
            attach(session, guide: RunGuide(day: day))
            let start = Date()
            session.startActivity(with: start)
            try await builder?.beginCollection(at: start)
            phase = .running
            startRoute()
            WKInterfaceDevice.current().play(.start)
        } catch {
            session?.end()
            detach()
            phase = .idle
            problem = .couldNotStart
        }
    }

    /// Picks up a run HealthKit kept alive while the app was gone.
    func recover() async {
        guard phase == .idle, let session = try? await store.recoverActiveWorkoutSession() else { return }
        let startDate = session.startDate ?? Date()
        attach(session, guide: RunGuide(day: WatchDay.load(from: AppGroup.sharedDefaults)?.asOf(startDate)))
        phase = session.state == .paused ? .paused : .running
        readMetrics()
        startRoute()
    }

    private static var configuration: HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .running
        configuration.locationType = .outdoor
        return configuration
    }

    private func attach(_ session: HKWorkoutSession, guide: RunGuide) {
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: store,
                                                     workoutConfiguration: session.workoutConfiguration)
        session.delegate = self
        builder.delegate = self
        self.session = session
        self.builder = builder
        self.guide = guide
        metrics = RunMetrics()
        rollingPace.reset()
        announced = nil
        stepClock?.cancel()
        stepClock = guide.isTimed ? Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self?.announceStep()
            }
        } : nil
    }

    private func detach() {
        stepClock?.cancel()
        stepClock = nil
        locationManager.stopUpdatingLocation()
        session = nil
        builder = nil
        routeBuilder = nil
        hasRoute = false
    }

    private func requestHealthAccess() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute()]
        let read: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute(),
            HKQuantityType(.heartRate),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.distanceWalkingRunning),
            HKQuantityType(.stepCount),
            HKQuantityType(.runningPower),
            HKQuantityType(.runningStrideLength),
            HKQuantityType(.runningSpeed),
        ]
        try? await store.requestAuthorization(toShare: share, read: read)
        return store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized
    }

    private func requestLocationAccess() async {
        guard locationManager.authorizationStatus == .notDetermined else { return }
        await withCheckedContinuation { continuation in
            locationAnswer = continuation
            locationManager.requestWhenInUseAuthorization()
        }
    }

    private func startRoute() {
        let status = locationManager.authorizationStatus
        guard status == .authorizedWhenInUse || status == .authorizedAlways else { return }
        routeBuilder = builder?.seriesBuilder(for: HKSeriesType.workoutRoute()) as? HKWorkoutRouteBuilder
        locationManager.desiredAccuracy = kCLLocationAccuracyBest
        locationManager.activityType = .fitness
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.startUpdatingLocation()
    }

    // MARK: - During the run

    func togglePause() {
        if phase == .paused { session?.resume() } else { session?.pause() }
    }

    private func readMetrics() {
        guard let builder else { return }
        func quantity(_ id: HKQuantityTypeIdentifier) -> HKStatistics? { builder.statistics(for: HKQuantityType(id)) }

        metrics.heartRate = quantity(.heartRate)?.mostRecentQuantity()?.doubleValue(for: Self.bpm)
        metrics.averageHeartRate = quantity(.heartRate)?.averageQuantity()?.doubleValue(for: Self.bpm)
        metrics.powerWatts = quantity(.runningPower)?.mostRecentQuantity()?.doubleValue(for: .watt())
        metrics.strideMeters = quantity(.runningStrideLength)?.mostRecentQuantity()?.doubleValue(for: .meter())
        // Health has no live cadence: steps a minute are the speed over the
        // length of a step.
        if let speed = quantity(.runningSpeed)?.mostRecentQuantity()?
            .doubleValue(for: .meter().unitDivided(by: .second())),
           let stride = metrics.strideMeters, stride > 0 {
            metrics.cadenceSpm = speed / stride * 60
        }
        let elapsed = builder.elapsedTime(at: Date())
        if let distance = quantity(.distanceWalkingRunning)?.sumQuantity()?.doubleValue(for: .meter()) {
            metrics.distanceMeters = distance
            rollingPace.add(meters: distance, at: elapsed)
        }
        metrics.paceSecPerKm = rollingPace.secondsPerKm(at: elapsed)
        announceStep()
    }

    /// Taps the wrist when a step ends, and once more at the goal.
    private func announceStep() {
        let position = guide.position(atMeters: metrics.distanceMeters, seconds: elapsedSeconds(at: Date()))
        defer { announced = position }
        guard phase == .running, let announced else { return }
        switch (announced, position) {
        case (.step(let old, _), .step(let new, _)) where new != old:
            WKInterfaceDevice.current().play(.notification)
        case (.timedStep(let old, _), .timedStep(let new, _)) where new != old:
            WKInterfaceDevice.current().play(.notification)
        case (.step, .complete), (.timed, .complete), (.timedStep, .complete):
            WKInterfaceDevice.current().play(.success)
        default:
            break
        }
    }

    // MARK: - Ending

    /// Stops the run and saves it, once HealthKit confirms it has stopped.
    func end() {
        guard phase == .running || phase == .paused else { return }
        phase = .saving
        locationManager.stopUpdatingLocation()
        session?.stopActivity(with: Date())
    }

    /// Ends the run and keeps nothing of it.
    func discard() {
        guard phase == .running || phase == .paused else { return }
        phase = .idle
        routeBuilder?.discard()
        builder?.discardWorkout()
        session?.end()
        detach()
    }

    func dismissSummary() { phase = .idle }

    private func finish(at date: Date) async {
        guard let builder, let session else { return }
        // A session that ended on its own arrives here twice: stopped, then
        // ended. The first one saves.
        self.builder = nil
        phase = .saving
        let duration = builder.elapsedTime(at: date)
        var workout: HKWorkout?
        var isSaved = false
        do {
            try await builder.endCollection(at: date)
            // Nil on a locked watch, where the workout is saved all the same.
            workout = try await builder.finishWorkout()
            isSaved = true
            if let workout, hasRoute { _ = try? await routeBuilder?.finishRoute(with: workout, metadata: nil) }
        } catch {
            isSaved = false
        }
        let run = record(workout: workout, builder: builder, end: date, duration: duration)
        session.end()
        detach()
        if isSaved { WatchDayReceiver.shared.keep(run) }
        phase = .finished(run, isSaved: isSaved)
        WKInterfaceDevice.current().play(isSaved ? .stop : .failure)
    }

    private func record(workout: HKWorkout?, builder: HKLiveWorkoutBuilder,
                        end: Date, duration: TimeInterval) -> RunRecord {
        let seconds = workout?.duration ?? duration
        let meters = metrics.distanceMeters
        return RunRecord(
            id: workout?.uuid ?? UUID(),
            startDate: workout?.startDate ?? builder.startDate ?? end.addingTimeInterval(-duration),
            endDate: workout?.endDate ?? end,
            distanceMeters: meters,
            durationSeconds: seconds,
            activeEnergyKcal: builder.statistics(for: HKQuantityType(.activeEnergyBurned))?
                .sumQuantity()?.doubleValue(for: .kilocalorie()),
            averageHeartRate: metrics.averageHeartRate,
            averagePace: meters >= 10 ? seconds / (meters / 1_000) : nil
        )
    }

    /// `id` tells the session that changed: a discarded run's last event may
    /// arrive after the next run has started.
    private func sessionChanged(_ id: ObjectIdentifier, to state: HKWorkoutSessionState, at date: Date) async {
        guard let session, ObjectIdentifier(session) == id else { return }
        switch state {
        case .running where phase == .paused:
            rollingPace.reset()
            phase = .running
        case .paused where phase == .running:
            metrics.paceSecPerKm = nil
            phase = .paused
        case .stopped, .ended:
            // Also when the system ended it, as another app's workout does.
            if phase == .running || phase == .paused || phase == .saving { await finish(at: date) }
        default:
            break
        }
    }
}

// MARK: - HealthKit delegates

extension WorkoutSessionManager: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession,
                                    didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState,
                                    date: Date) {
        let id = ObjectIdentifier(workoutSession)
        Task { @MainActor in await self.sessionChanged(id, to: toState, at: date) }
    }

    /// A failed session keeps what it collected: save it like an ended one.
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        let id = ObjectIdentifier(workoutSession)
        Task { @MainActor in await self.sessionChanged(id, to: .ended, at: Date()) }
    }
}

extension WorkoutSessionManager: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder,
                                    didCollectDataOf collectedTypes: Set<HKSampleType>) {
        Task { @MainActor in self.readMetrics() }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}

// MARK: - Location

extension WorkoutSessionManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        guard status != .notDetermined else { return }
        Task { @MainActor in
            self.locationAnswer?.resume()
            self.locationAnswer = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // Apple's advice for routes: leave out readings worse than 50 m.
        let good = locations.filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 50 }
        guard !good.isEmpty else { return }
        Task { @MainActor in
            guard self.phase == .running, let routeBuilder = self.routeBuilder else { return }
            self.hasRoute = true
            routeBuilder.insertRouteData(good) { _, _ in }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {}
}
