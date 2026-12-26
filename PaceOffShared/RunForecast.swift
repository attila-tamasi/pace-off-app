// RunForecast.swift
// The hourly forecast as Pace Off keeps it on the phone, and when it's worth
// asking Apple Weather for a new one. The morning push is written hours
// before it fires, often from the background, where iOS gives no location:
// so the last known place is kept beside the forecast, and both live in one
// JSON file in the App Group container. Pure but for that file.

import Foundation

/// Roughly where the runner is: rounded to about a kilometre, which is all
/// a forecast needs.
public struct WeatherPlace: Codable, Sendable, Equatable {
    public let latitude: Double
    public let longitude: Double
    /// When the phone was last known to be here.
    public let seenAt: Date

    public init(latitude: Double, longitude: Double, seenAt: Date) {
        self.latitude = (latitude * 100).rounded() / 100
        self.longitude = (longitude * 100).rounded() / 100
        self.seenAt = seenAt
    }

    /// Kilometres between two places, on a sphere.
    public func distanceKm(to other: WeatherPlace) -> Double {
        let radians = Double.pi / 180
        let dLat = (other.latitude - latitude) * radians
        let dLon = (other.longitude - longitude) * radians
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(latitude * radians) * cos(other.latitude * radians) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * 6_371 * asin(min(1, a.squareRoot()))
    }
}

/// The hours fetched for one place.
public struct RunForecast: Codable, Sendable, Equatable {
    public let place: WeatherPlace
    public let fetchedAt: Date
    public let hours: [HourlyWeather]

    /// A forecast older than this says nothing any more.
    public static let maxAge: TimeInterval = 12 * 3_600

    public init(place: WeatherPlace, fetchedAt: Date, hours: [HourlyWeather]) {
        self.place = place
        self.fetchedAt = fetchedAt
        self.hours = hours
    }

    /// Whether the forecast may still be quoted at `date`.
    public func isFresh(at date: Date) -> Bool {
        date.timeIntervalSince(fetchedAt) <= Self.maxAge
    }
}

/// What the file holds: the place outlives a failed fetch, so the next
/// background refresh can try again.
public struct RunWeatherCache: Codable, Sendable, Equatable {
    public var place: WeatherPlace?
    public var forecast: RunForecast?

    public static let filename = "run-weather.json"

    /// A place not confirmed for this long may no longer be where the
    /// runner is, so nothing more is fetched for it.
    public static let placeMaxAge: TimeInterval = 7 * 86_400
    /// Moving further than this makes the forecast another town's.
    public static let movedKm = 25.0

    public init(place: WeatherPlace? = nil, forecast: RunForecast? = nil) {
        self.place = place
        self.forecast = forecast
    }

    /// The place to fetch a forecast for now, or nil when the one kept still
    /// serves. Two or three calls a day: one when the last is too old, or
    /// was fetched somewhere else, and one in the twelve hours before the
    /// morning push, so the push has a forecast it may quote.
    public func placeToFetch(now: Date, nextMorningPush: Date) -> WeatherPlace? {
        guard let place, now.timeIntervalSince(place.seenAt) <= Self.placeMaxAge else { return nil }
        guard let forecast, forecast.isFresh(at: now),
              forecast.place.distanceKm(to: place) <= Self.movedKm else { return place }
        let pushIsNear = nextMorningPush.timeIntervalSince(now) <= RunForecast.maxAge
        return pushIsNear && !forecast.isFresh(at: nextMorningPush) ? place : nil
    }

    // MARK: - The file

    public static func load(from container: URL?) -> RunWeatherCache {
        guard let url = container?.appendingPathComponent(filename),
              let data = try? Data(contentsOf: url),
              let cache = try? JSONDecoder().decode(RunWeatherCache.self, from: data)
        else { return RunWeatherCache() }
        return cache
    }

    public func save(to container: URL?) {
        guard let url = container?.appendingPathComponent(Self.filename),
              let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }

    public static func erase(in container: URL?) {
        guard let url = container?.appendingPathComponent(filename) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

/// What the forecast needs to know of a run: how long it takes, and the pace
/// band to ease in the heat, as it is without weather.
public struct RunForWeather: Codable, Sendable, Equatable {
    public let minutes: Double
    public let paceMinSecPerKm: Double?
    public let paceMaxSecPerKm: Double?

    public init(minutes: Double, paceMinSecPerKm: Double? = nil, paceMaxSecPerKm: Double? = nil) {
        self.minutes = minutes
        self.paceMinSecPerKm = paceMinSecPerKm
        self.paceMaxSecPerKm = paceMaxSecPerKm
    }

    public var hasPace: Bool { paceMinSecPerKm != nil && paceMaxSecPerKm != nil }

    /// Tomorrow's run before its distance is known: an hour.
    static let unknown = RunForWeather(minutes: 60)

    /// The day's run, or nil when there's none to place: rest, strength and
    /// race days.
    public init?(_ prescription: DayPrescription) {
        let prescription = prescription.withoutHeat
        guard prescription.kind == .run,
              let minutes = prescription.durationSeconds.map({ $0 / 60 })
                ?? RunWindowPlanner.runMinutes(planWorkout: prescription.runWorkout,
                                               targetKm: prescription.distanceKm)
        else { return nil }
        let hasPace = prescription.durationSeconds == nil
        self.init(minutes: minutes, paceMinSecPerKm: hasPace ? prescription.paceMinSecPerKm : nil,
                  paceMaxSecPerKm: hasPace ? prescription.paceMaxSecPerKm : nil)
    }

    public init?(_ workout: Workout) {
        guard let minutes = RunWindowPlanner.runMinutes(planWorkout: workout, targetKm: nil) else { return nil }
        let hasPace = workout.paceMinSecPerKm > 0
        self.init(minutes: minutes, paceMinSecPerKm: hasPace ? workout.paceMinSecPerKm : nil,
                  paceMaxSecPerKm: hasPace ? workout.paceMaxSecPerKm : nil)
    }

    /// When to run, from `date` on, by a forecast that's still fresh then.
    public func window(in forecast: RunForecast?, from date: Date,
                       calendar: Calendar = .current, format: WeatherFormat = .runner) -> RunWindow? {
        guard let forecast, forecast.isFresh(at: date) else { return nil }
        return RunWindowPlanner.window(forecast: forecast.hours, runMinutes: minutes, from: date,
                                       calendar: calendar, format: format)
    }

    /// How warm the run will feel: the mean over its window from `date` on,
    /// or, once no window is left in the day, over the hours a run started
    /// at `date` takes. Nil without a fresh forecast for them.
    public func feelsLikeC(in forecast: RunForecast?, from date: Date, calendar: Calendar = .current) -> Double? {
        if let window = window(in: forecast, from: date, calendar: calendar) { return window.feelsLikeC }
        guard let forecast, forecast.isFresh(at: date) else { return nil }
        let end = date.addingTimeInterval(minutes * 60)
        let hours = forecast.hours.filter { $0.date < end && $0.date.addingTimeInterval(3_600) > date }
        return hours.isEmpty ? nil : hours.reduce(0) { $0 + $1.feelsLikeC } / Double(hours.count)
    }
}
