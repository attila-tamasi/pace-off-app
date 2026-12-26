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
}
