// HeatEasing.swift
// How much slower to run in the heat. Endurance pace is best at about 10 to
// 17.5 °C and falls 0.3 to 0.4% for each degree beyond, more for slower
// runners, so from 15 °C feels-like each pace band slows by 0.4% a degree,
// up to 8%. Never faster, whatever the cold. Pure.

import Foundation

public struct HeatEasing: Codable, Sendable, Equatable {

    public static let comfortableC = 15.0
    public static let slowdownPerDegree = 0.004
    public static let most = 0.08

    /// The mean feels-like temperature of the run's window.
    public let feelsLikeC: Double

    /// Nil when the heat takes less than half a percent.
    public init?(feelsLikeC: Double) {
        self.feelsLikeC = feelsLikeC
        guard percent >= 1 else { return nil }
    }

    /// 0.04 for 4% slower.
    public var slowdown: Double {
        min(Self.most, max(0, (feelsLikeC - Self.comfortableC) * Self.slowdownPerDegree))
    }

    public var percent: Int { Int((slowdown * 100).rounded()) }

    public func eased(_ secPerKm: Double) -> Double { secPerKm * (1 + slowdown) }

    /// "Paces eased 4% for 26 °C".
    public func note(_ format: WeatherFormat = .runner) -> String {
        String(localized: "Paces eased \(percent)% for \(format.degrees(feelsLikeC))")
    }

    // MARK: - What the runner was shown

    private struct Shown: Codable {
        let day: Date
        let heat: HeatEasing
    }

    /// The easing today's paces were last shown with, so a finished run is
    /// held to the pace that was asked for. Nil when there was none.
    public static func shown(in defaults: UserDefaults?, now: Date = Date(),
                             calendar: Calendar = .current) -> HeatEasing? {
        guard let data = defaults?.data(forKey: AppGroup.Keys.heatShown),
              let shown = try? JSONDecoder().decode(Shown.self, from: data),
              calendar.isDate(shown.day, inSameDayAs: now)
        else { return nil }
        return shown.heat
    }

    public static func saveShown(_ heat: HeatEasing?, in defaults: UserDefaults?, now: Date = Date()) {
        let data = heat.flatMap { try? JSONEncoder().encode(Shown(day: now, heat: $0)) }
        if let data {
            defaults?.set(data, forKey: AppGroup.Keys.heatShown)
        } else {
            defaults?.removeObject(forKey: AppGroup.Keys.heatShown)
        }
    }
}
