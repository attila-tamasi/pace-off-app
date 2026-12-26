// HeatEasingTests.swift
// Heat slows the pace band: 0.4% a degree above 15 °C feels-like, 8% at
// most, never faster, on every surface that names the pace.

import XCTest
@testable import PaceOff

final class HeatEasingTests: XCTestCase {

    private let cal = Calendar.current
    private let format = WeatherFormat(locale: Locale(identifier: "en_GB"))
    private let easy = Workout(kind: .easy, distanceMeters: 8_000, paceMinSecPerKm: 300, paceMaxSecPerKm: 330)

    private func at(_ hour: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 7, day: 8, hour: hour))!
    }

    private func forecast(feelsLike: Double, daylight: Bool = true) -> RunForecast {
        RunForecast(place: WeatherPlace(latitude: 47.5, longitude: 19, seenAt: at(5)), fetchedAt: at(5),
                    hours: (0..<24).map {
                        HourlyWeather(date: at(0).addingTimeInterval(Double($0) * 3_600), temperatureC: feelsLike,
                                      feelsLikeC: feelsLike, precipitationChance: 0, precipitationMm: 0,
                                      windKmh: 5, isDaylight: daylight)
                    })
    }

    private func day(_ workout: Workout, runToday: Double = 0) -> DayPrescription {
        DayPrescription.make(planStatus: PlanDayStatus(workout: workout, isCompleted: false), readiness: nil,
                             target: nil, easyPace: nil, longestRunTodayMeters: runToday)!
    }

    func test_theRule() {
        XCTAssertNil(HeatEasing(feelsLikeC: -10))
        XCTAssertNil(HeatEasing(feelsLikeC: 15))
        XCTAssertNil(HeatEasing(feelsLikeC: 16), "0.4% isn't worth a word")
        XCTAssertEqual(HeatEasing(feelsLikeC: 25)?.slowdown ?? 0, 0.04, accuracy: 1e-9)
        XCTAssertEqual(HeatEasing(feelsLikeC: 45)?.slowdown ?? 0, 0.08, accuracy: 1e-9)
        XCTAssertEqual(HeatEasing(feelsLikeC: 26)?.note(format), "Paces eased 4% for 26 °C")
    }

    func test_theBandSlows_andComesBack() {
        let hot = day(easy).eased(forFeelsLikeC: 25)
        XCTAssertEqual(hot.paceMinSecPerKm ?? 0, 312, accuracy: 1e-6)
        XCTAssertEqual(hot.paceMaxSecPerKm ?? 0, 343.2, accuracy: 1e-6)
        XCTAssertEqual(hot.distanceMeters, 8_000)
        XCTAssertEqual(hot.withoutHeat.paceMinSecPerKm ?? 0, 300, accuracy: 1e-6)
        XCTAssertNil(hot.withoutHeat.heat)
        // A new forecast starts from the plan's band, not the eased one.
        XCTAssertEqual(hot.eased(forFeelsLikeC: 35).paceMinSecPerKm ?? 0, 324, accuracy: 1e-6)
        XCTAssertNil(hot.eased(forFeelsLikeC: 10).heat)
    }

    func test_nothingToEase_staysAsItIs() {
        XCTAssertEqual(day(easy).eased(forFeelsLikeC: nil), day(easy))
        XCTAssertEqual(day(easy, runToday: 8_000).eased(forFeelsLikeC: 30), day(easy, runToday: 8_000))
        XCTAssertEqual(day(.rest).eased(forFeelsLikeC: 30), day(.rest))
        let race = Workout(kind: .race, distanceMeters: 10_000, paceMinSecPerKm: 0, paceMaxSecPerKm: 0)
        XCTAssertEqual(day(race).eased(forFeelsLikeC: 30), day(race))
    }

    private func pushes(_ prescription: DayPrescription) -> [DailyPush] {
        DailyPushPlanner(calendar: cal).pushes(for: DailyPushPlanner.Inputs(
            now: at(6), body: "Run.", runs: [], plan: nil,
            planStatus: PlanDayStatus(workout: easy, isCompleted: false), prescription: prescription))
    }

    func test_theMorningPush_easesOnce_whetherOrNotTodayAlreadyDid() {
        let hot = forecast(feelsLike: 25)
        for prescription in [day(easy), day(easy).eased(forFeelsLikeC: 25)] {
            let morning = pushes(prescription).first
            XCTAssertEqual(morning?.text(forecast: hot, calendar: cal, format: format, units: .metric)
                            .replacingOccurrences(of: "\\b0(\\d:)", with: "$1", options: .regularExpression),
                           "Dry and 25 °C 8:00–9:00. Today's plan: 8.0 km · 5:12–5:43/km. "
                           + "Paces eased 4% for 25 °C. (\u{F8FF} Weather)")
            // The forecast gone, the plan's own pace.
            XCTAssertEqual(morning?.text(forecast: nil), "Today's plan: 8.0 km · 5:00–5:30/km.")
        }
    }

    /// Cool until noon, then hot: the reminder goes by the heat ahead of it,
    /// not by the morning the runner missed, and says nothing of a window.
    func test_theAfternoonPush_goesByItsOwnHours() {
        let hours = forecast(feelsLike: 25).hours
        let cool = forecast(feelsLike: 15).hours
        let day8 = RunForecast(place: WeatherPlace(latitude: 47.5, longitude: 19, seenAt: at(6)), fetchedAt: at(6),
                               hours: Array(cool[..<12] + hours[12...]))
        for prescription in [day(easy), day(easy).eased(forFeelsLikeC: 35)] {
            let afternoon = pushes(prescription).first { $0.slot == .afternoon }
            XCTAssertEqual(afternoon?.text(forecast: day8, calendar: cal, format: format, units: .metric),
                           "Reminder: Today's plan: 8.0 km · 5:12–5:43/km. "
                           + "Paces eased 4% for 25 °C. (\u{F8FF} Weather)")
            XCTAssertEqual(afternoon?.text(forecast: nil, calendar: cal, format: format, units: .metric),
                           "Reminder: Today's plan: 8.0 km · 5:00–5:30/km.")
        }
    }

    func test_theHeatStays_onceNoWindowIsLeft() {
        let run = RunForWeather(day(easy))
        let late = at(20).addingTimeInterval(300)
        let hot = RunForecast(place: WeatherPlace(latitude: 47.5, longitude: 19, seenAt: at(18)), fetchedAt: at(18),
                              hours: forecast(feelsLike: 30).hours)
        XCTAssertNil(run?.window(in: hot, from: late, calendar: cal, format: format))
        XCTAssertEqual(run?.feelsLikeC(in: hot, from: late, calendar: cal) ?? 0, 30, accuracy: 1e-9)
        XCTAssertNil(run?.feelsLikeC(in: nil, from: late, calendar: cal))
        XCTAssertNil(run?.feelsLikeC(in: forecast(feelsLike: 30), from: late, calendar: cal), "fetched 15 hours ago")
    }

    func test_aFinishedRun_keepsTheEasingItWasShownWith() throws {
        let name = "HeatEasingTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        HeatEasing.saveShown(HeatEasing(feelsLikeC: 25), in: defaults, now: at(8))
        XCTAssertNil(HeatEasing.shown(in: defaults, now: at(8).addingTimeInterval(86_400), calendar: cal))

        let done = day(easy, runToday: 8_000).eased(by: HeatEasing.shown(in: defaults, now: at(20), calendar: cal))
        XCTAssertTrue(done.isDone)
        let row = LedgerPrescription(done, readiness: nil)
        XCTAssertEqual(row.paceMinSecPerKm ?? 0, 312, accuracy: 1e-6)
        XCTAssertEqual(row.heat, HeatEasing(feelsLikeC: 25))

        HeatEasing.saveShown(nil, in: defaults, now: at(9))
        XCTAssertNil(HeatEasing.shown(in: defaults, now: at(9), calendar: cal))
    }

    func test_aDarkWindow_suggestsACheckIn() {
        let text = pushes(day(easy)).first?.text(forecast: forecast(feelsLike: 10, daylight: false),
                                                 calendar: cal, format: format, units: .metric)
        XCTAssertEqual(text?.contains(RunWindow.darkNote), true)
    }

    func test_theWatchsRun_isEased_warmUpIncluded() {
        let threshold = Workout(kind: .threshold, distanceMeters: 9_000, paceMinSecPerKm: 280, paceMaxSecPerKm: 290)
        // 8 July 2026 is a Wednesday.
        let days = Weekday.allCases.map { TrainingDay(weekday: $0, workout: $0 == .wednesday ? threshold : easy) }
        let plan = TrainingPlan(goal: .tenK, tier: .medium, longRunDay: .sunday,
                                weeks: [TrainingWeek(index: 1, days: days)], vdot: 45, usedBeginnerDefault: false,
                                createdAt: cal.date(from: DateComponents(year: 2026, month: 7, day: 6, hour: 9))!)
        let hot = day(threshold).eased(forFeelsLikeC: 25)
        let run = WatchSchedulePlanner.runs(plan: plan, today: at(6), prescription: hot, limit: 1).first
        XCTAssertEqual(run?.blocks.warmUp?.paceMinSecPerKm ?? 0, 312, accuracy: 1e-6)
        XCTAssertEqual(run?.blocks.blocks.first?.steps.first?.paceMinSecPerKm ?? 0, 291.2, accuracy: 1e-6)
    }
}
