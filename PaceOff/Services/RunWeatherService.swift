// RunWeatherService.swift
// The forecast behind "when to run": Apple Weather (WeatherKit) for the
// runner's approximate location, kept on the phone (`RunWeatherCache`).
//
// Off until the runner turns on "Weather-aware advice" in Profile, which is
// when iOS asks for the location. The permission is When In Use, so only the
// foreground refresh looks where the phone is; the background refresh asks
// for the forecast of the last known place. Without permission, forecast or
// network, everything reads as it does without weather.
//
// The rounded location goes to Apple's WeatherKit and nowhere else.

import CoreLocation
import Foundation
import Observation
import WeatherKit
import os

@MainActor
@Observable
public final class RunWeatherService {

    public static let shared = RunWeatherService()

    /// Apple's page of the sources behind Apple Weather, linked wherever
    /// the app shows weather.
    public static let sourcesURL = URL(string: "https://developer.apple.com/weatherkit/data-source-attribution/")!

    /// The Profile switch, stored in App Group defaults.
    public private(set) var isEnabled: Bool
    /// iOS doesn't give Pace Off the location: only Settings can change that.
    public private(set) var isDenied = false
    /// The last forecast fetched. Whoever quotes it checks `isFresh(at:)`.
    public private(set) var forecast: RunForecast?

    @ObservationIgnored private var place: WeatherPlace?
    @ObservationIgnored private let locator = ApproximateLocator()
    @ObservationIgnored private var running: Task<Bool, Never>?
    @ObservationIgnored private let log = Logger(subsystem: "com.paceoff.app", category: "Weather")

    /// How long a refresh waits for Apple Weather: a background refresh has
    /// about 30 seconds in all.
    private static let fetchTimeout: Duration = .seconds(10)
    /// A place this recent isn't looked up again.
    private static let placeKeptFor: TimeInterval = 3_600

    private init() {
        isEnabled = AppGroup.sharedDefaults?.bool(forKey: AppGroup.Keys.weatherAdvice) ?? false
        if isEnabled {
            let cache = RunWeatherCache.load(from: AppGroup.containerURL)
            place = cache.place
            forecast = cache.forecast
        }
    }

    /// The Profile switch. On asks iOS for the location if it never has and
    /// fetches a first forecast; off forgets the place and the forecast.
    public func setEnabled(_ on: Bool) async {
        isEnabled = on
        AppGroup.sharedDefaults?.set(on, forKey: AppGroup.Keys.weatherAdvice)
        if on {
            await refresh(inForeground: true)
        } else {
            forget()
            await NotificationScheduler.shared.updateWeather()
        }
    }

    /// Reads again what iOS allows, for Profile's hint after a visit to
    /// Settings.
    public func checkPermission() {
        isDenied = isEnabled && [.denied, .restricted].contains(locator.status)
    }

    /// Fetches a new forecast when the kept one no longer serves
    /// (`RunWeatherCache.placeToFetch`), and rewrites the scheduled morning
    /// pushes with it. Returns whether the forecast changed.
    @discardableResult
    public func refresh(inForeground: Bool) async -> Bool {
        // A background refresh never waits for a permission prompt.
        if let running { return inForeground ? await running.value : false }
        let task = Task { await self.fetchIfNeeded(inForeground: inForeground) }
        running = task
        let changed = await task.value
        running = nil
        return changed
    }

    /// The runner's data is being deleted; the file goes with the rest.
    public func reset() {
        isEnabled = false
        isDenied = false
        forget()
    }

    private func forget() {
        place = nil
        forecast = nil
        RunWeatherCache.erase(in: AppGroup.containerURL)
    }

    /// Still wanted: not switched off, signed out or deleted meanwhile.
    private var isWanted: Bool { isEnabled && AppGroup.isRunnerSetUp }

    private func fetchIfNeeded(inForeground: Bool) async -> Bool {
        guard isWanted else { return false }
        if inForeground { await locator.requestPermissionIfNeeded() }
        checkPermission()
        guard isWanted else { return false }
        if isDenied {
            // The runner took the location back: so goes what came from it.
            let had = forecast != nil
            forget()
            if had { await NotificationScheduler.shared.updateWeather() }
            return had
        }
        guard locator.isAllowed else { return false }

        let now = Date()
        let placeIsOld = place.map { now.timeIntervalSince($0.seenAt) > Self.placeKeptFor } ?? true
        if inForeground, placeIsOld, let found = await locator.locate() {
            guard isWanted else { return false }
            place = WeatherPlace(latitude: found.latitude, longitude: found.longitude, seenAt: now)
            save()
        }

        let cache = RunWeatherCache(place: place, forecast: forecast)
        guard let target = cache.placeToFetch(now: now, nextMorningPush: nextMorningPush(after: now)) else { return false }
        guard let hours = await Self.hours(at: target, from: now, timeout: Self.fetchTimeout), !hours.isEmpty else {
            log.error("No forecast from Apple Weather; the last one stays")
            return false
        }
        guard isWanted else { return false }
        forecast = RunForecast(place: target, fetchedAt: now, hours: hours)
        save()
        await NotificationScheduler.shared.updateWeather()
        return true
    }

    private func save() {
        RunWeatherCache(place: place, forecast: forecast).save(to: AppGroup.containerURL)
    }

    private func nextMorningPush(after now: Date) -> Date {
        let schedule = DailyPushPlanner.Schedule.stored(in: AppGroup.sharedDefaults)
        let time = schedule.time(of: .morning)
        return Calendar.current.nextDate(after: now, matching: DateComponents(hour: time.hour, minute: time.minute),
                                         matchingPolicy: .nextTime) ?? now
    }

    // MARK: - WeatherKit

    /// The hourly forecast from `now` to the end of tomorrow, or nil when
    /// Apple Weather fails or takes longer than `timeout`, whether or not
    /// its call notices being cancelled.
    nonisolated private static func hours(at place: WeatherPlace, from now: Date, timeout: Duration) async -> [HourlyWeather]? {
        let once = OnceFlag()
        return await withCheckedContinuation { continuation in
            let fetch = Task {
                let hours = try? await fetchHours(at: place, from: now)
                if once.claim() { continuation.resume(returning: hours) }
            }
            Task {
                try? await Task.sleep(for: timeout)
                if once.claim() {
                    fetch.cancel()
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    nonisolated private static func fetchHours(at place: WeatherPlace, from now: Date) async throws -> [HourlyWeather] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: 2, to: today) ?? now.addingTimeInterval(48 * 3_600)
        let hourly = try await WeatherService.shared.weather(
            for: CLLocation(latitude: place.latitude, longitude: place.longitude),
            including: .hourly(startDate: now, endDate: end))
        return hourly.forecast.map { hour in
            HourlyWeather(date: hour.date,
                          temperatureC: hour.temperature.converted(to: .celsius).value,
                          feelsLikeC: hour.apparentTemperature.converted(to: .celsius).value,
                          precipitationChance: hour.precipitationChance,
                          precipitationMm: hour.precipitationAmount.converted(to: .millimeters).value,
                          windKmh: hour.wind.speed.converted(to: .kilometersPerHour).value,
                          isDaylight: hour.isDaylight)
        }
    }
}

// MARK: - The day by the forecast

extension DayPrescription {
    /// The hours to run it in, from the morning push on, or from `now` after
    /// it. Nil without a fresh forecast.
    @MainActor func window(in forecast: RunForecast?, now: Date) -> RunWindow? {
        let start = DailyPushPlanner.Schedule.stored(in: AppGroup.sharedDefaults).windowStart(now: now)
        return RunForWeather(self)?.window(in: forecast, from: start)
    }

    /// The day with its paces eased for the heat in that window, or from
    /// `now` on once none is left. A finished run keeps the easing it was
    /// shown with.
    @MainActor func eased(for forecast: RunForecast?, now: Date) -> DayPrescription {
        let defaults = AppGroup.sharedDefaults
        guard !isDone else { return eased(by: HeatEasing.shown(in: defaults, now: now)) }
        let start = DailyPushPlanner.Schedule.stored(in: defaults).windowStart(now: now)
        let day = eased(forFeelsLikeC: RunForWeather(self)?.feelsLikeC(in: forecast, from: start))
        HeatEasing.saveShown(day.heat, in: defaults, now: now)
        return day
    }
}

// MARK: - Location

/// One reading of the phone's approximate location at a time.
@MainActor
private final class ApproximateLocator: NSObject, CLLocationManagerDelegate {

    private let manager = CLLocationManager()
    private var answers: [CheckedContinuation<Void, Never>] = []
    private var readings: [CheckedContinuation<CLLocationCoordinate2D?, Never>] = []

    override init() {
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyReduced
        manager.delegate = self
    }

    var status: CLAuthorizationStatus { manager.authorizationStatus }
    var isAllowed: Bool { status == .authorizedWhenInUse || status == .authorizedAlways }

    /// Returns once the runner has answered, at once if they already had.
    func requestPermissionIfNeeded() async {
        guard status == .notDetermined else { return }
        await withCheckedContinuation { continuation in
            answers.append(continuation)
            manager.requestWhenInUseAuthorization()
        }
    }

    /// The approximate location, nil when iOS can't tell.
    func locate() async -> CLLocationCoordinate2D? {
        await withCheckedContinuation { continuation in
            readings.append(continuation)
            if readings.count == 1 { manager.requestLocation() }
        }
    }

    private func finish(_ coordinate: CLLocationCoordinate2D?) {
        let waiting = readings
        readings = []
        waiting.forEach { $0.resume(returning: coordinate) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager.authorizationStatus != .notDetermined else { return }
        Task { @MainActor in
            let waiting = self.answers
            self.answers = []
            waiting.forEach { $0.resume() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coordinate = locations.last?.coordinate
        Task { @MainActor in self.finish(coordinate) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        Task { @MainActor in self.finish(nil) }
    }
}
