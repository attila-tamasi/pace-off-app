// RunForecastTests.swift
// The forecast in the morning push: named when it's fresh as the push fires,
// the push untouched without one, and Apple Weather asked only when needed.

import XCTest
@testable import PaceOff

final class RunForecastTests: XCTestCase {

    private let cal = Calendar.current
    private let format = WeatherFormat(locale: Locale(identifier: "en_GB"))
    private let easy = Workout(kind: .easy, distanceMeters: 8_000, paceMinSecPerKm: 330, paceMaxSecPerKm: 350)

    /// 2026-01-05 is a Monday.
    private func date(day: Int, hour: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 1, day: day, hour: hour))!
    }

    private func place(_ latitude: Double = 47.5, seen: Date? = nil) -> WeatherPlace {
        WeatherPlace(latitude: latitude, longitude: 19.04, seenAt: seen ?? date(day: 7, hour: 6))
    }

    /// Two days of dry daylight from Wednesday, with rain from 16:00.
    private func forecast(fetched: Date, celsius: Double = 12) -> RunForecast {
        let start = date(day: 7, hour: 0)
        let hours = (0..<48).map { offset in
            HourlyWeather(date: start.addingTimeInterval(Double(offset) * 3_600),
                          temperatureC: celsius, feelsLikeC: celsius,
                          precipitationChance: offset % 24 >= 16 ? 0.9 : 0, precipitationMm: 0,
                          windKmh: 5, isDaylight: true)
        }
        return RunForecast(place: place(), fetchedAt: fetched, hours: hours)
    }

    private func pushes(now: Date, prescription: DayPrescription?, plan: TrainingPlan? = nil,
                        status: PlanDayStatus? = nil) -> [DailyPush] {
        DailyPushPlanner(calendar: cal).pushes(for: DailyPushPlanner.Inputs(
            now: now, body: "Run 8 km.", runs: [], plan: plan, planStatus: status, prescription: prescription))
    }

    private func planDay(_ workout: Workout) -> (DayPrescription?, PlanDayStatus) {
        let status = PlanDayStatus(workout: workout, isCompleted: false)
        return (DayPrescription.make(planStatus: status, readiness: nil, target: nil, easyPace: nil), status)
    }

    private func text(_ push: DailyPush?, _ forecast: RunForecast?) -> String? {
        // The leading zero of 08:00 is the system's to keep or drop.
        push?.text(forecast: forecast, calendar: cal, format: format, units: .metric)
            .replacingOccurrences(of: "\\b0(\\d:)", with: "$1", options: .regularExpression)
    }

    // MARK: - The push

    func test_theMorningPush_leadsWithTheWindow_andNamesAppleWeather() {
        let (day, status) = planDay(easy)
        let morning = pushes(now: date(day: 7, hour: 6), prescription: day, status: status).first
        XCTAssertEqual(morning?.slot, .morning)
        XCTAssertEqual(text(morning, forecast(fetched: date(day: 7, hour: 5))),
                       "Dry and 12 °C 8:00–9:00; rain from 16:00. Today's plan: \(easy.summary). (\u{F8FF} Weather)")
    }

    func test_withoutAFreshForecast_thePushReadsAsItDid() {
        let (day, status) = planDay(easy)
        let morning = pushes(now: date(day: 7, hour: 6), prescription: day, status: status).first
        XCTAssertEqual(text(morning, nil), morning?.body)
        // Fetched at 19:00 the evening before: 13 hours old at 08:00.
        XCTAssertEqual(text(morning, forecast(fetched: date(day: 6, hour: 19))), morning?.body)
        // At 20:00: twelve, still good.
        XCTAssertNotEqual(text(morning, forecast(fetched: date(day: 6, hour: 20))), morning?.body)
    }

    func test_onlyMorningPushes_sayWhenToRun() {
        let (day, status) = planDay(easy)
        for push in pushes(now: date(day: 7, hour: 6), prescription: day, status: status) {
            let mild = forecast(fetched: push.fireDate.addingTimeInterval(-3_600))
            guard push.slot != .nextMorning else { continue }
            XCTAssertNotNil(push.run, push.slot.rawValue)
            XCTAssertEqual(text(push, mild) != push.body, push.slot == .morning, push.slot.rawValue)
        }
    }

    func test_heat_saysGoByEffort_onlyBesideAPace() {
        let hot = forecast(fetched: date(day: 7, hour: 5), celsius: 29)
        let (day, status) = planDay(easy)
        let withPace = text(pushes(now: date(day: 7, hour: 6), prescription: day, status: status).first, hot)
        XCTAssertEqual(withPace?.contains("Go by effort, not pace."), true)
        let noPace = DailyPush(slot: .morning, fireDate: date(day: 7, hour: 8), body: "Run 8 km.",
                               run: RunForWeather(minutes: 48))
        XCTAssertEqual(text(noPace, hot)?.contains("Go by effort"), false)
    }

    func test_restAndRaceDays_haveNoWeather() {
        for kind in [WorkoutKind.rest, .race] {
            let workout = kind == .rest ? Workout.rest
                : Workout(kind: .race, distanceMeters: 10_000, paceMinSecPerKm: 0, paceMaxSecPerKm: 0)
            let (day, status) = planDay(workout)
            let morning = pushes(now: date(day: 7, hour: 6), prescription: day, status: status).first
            XCTAssertEqual(morning?.slot, .morning)
            XCTAssertNil(morning?.run)
        }
    }

    func test_tomorrowsPush_carriesTheWindow_whenNoRefreshRunsBeforeIt() {
        // Wednesday 22:00, no plan: tomorrow's distance isn't known, an
        // hour's window is.
        let next = pushes(now: date(day: 7, hour: 22), prescription: nil).last { $0.slot == .nextMorning }
        XCTAssertEqual(text(next, forecast(fetched: date(day: 7, hour: 22))),
                       "Dry and 12 °C 8:00–9:00; rain from 16:00. \(DailyPushPlanner.newDayBody) (\u{F8FF} Weather)")
    }

    func test_aScheduledPush_survivesBeingKeptAsJSON() throws {
        let push = DailyPush(slot: .nextMorning, fireDate: date(day: 8, hour: 8), body: "Run.",
                             run: RunForWeather(minutes: 48, paceMinSecPerKm: 330, paceMaxSecPerKm: 350))
        XCTAssertEqual(try JSONDecoder().decode(DailyPush.self, from: JSONEncoder().encode(push)), push)
    }

    func test_tenMinutes_areTimedAsTen() {
        let status = PlanDayStatus(workout: easy, isCompleted: false)
        let day = DayPrescription.make(planStatus: status, readiness: nil, target: nil, easyPace: nil, minimumChosen: true)
        XCTAssertEqual(day.flatMap { RunForWeather($0) }, RunForWeather(minutes: 10))
    }

    func test_theWindowIsLookedFor_fromTheMorningPush_orFromNowAfterIt() {
        let schedule = DailyPushPlanner.Schedule.standard
        XCTAssertEqual(schedule.windowStart(now: date(day: 7, hour: 5), calendar: cal), date(day: 7, hour: 8))
        XCTAssertEqual(schedule.windowStart(now: date(day: 7, hour: 11), calendar: cal), date(day: 7, hour: 11))
    }

    // MARK: - When to ask Apple Weather

    func test_noPlace_orAnOldOne_fetchesNothing() {
        let now = date(day: 7, hour: 6), push = date(day: 7, hour: 8)
        XCTAssertNil(RunWeatherCache().placeToFetch(now: now, nextMorningPush: push))
        let old = place(seen: now.addingTimeInterval(-8 * 86_400))
        XCTAssertNil(RunWeatherCache(place: old).placeToFetch(now: now, nextMorningPush: push))
        XCTAssertEqual(RunWeatherCache(place: place()).placeToFetch(now: now, nextMorningPush: push), place())
    }

    func test_aFreshForecast_isKept_untilThePushNeedsANewerOne() {
        // Fetched at 09:00; the next push is tomorrow at 08:00.
        let cache = RunWeatherCache(place: place(), forecast: forecast(fetched: date(day: 7, hour: 9)))
        let push = date(day: 8, hour: 8)
        XCTAssertNil(cache.placeToFetch(now: date(day: 7, hour: 15), nextMorningPush: push))
        // From 20:00 a fetch still counts as fresh at the push.
        XCTAssertNotNil(cache.placeToFetch(now: date(day: 7, hour: 20), nextMorningPush: push))
        let evening = RunWeatherCache(place: place(), forecast: forecast(fetched: date(day: 7, hour: 20)))
        XCTAssertNil(evening.placeToFetch(now: date(day: 8, hour: 3), nextMorningPush: push))
    }

    func test_anotherTown_needsItsOwnForecast() {
        let now = date(day: 7, hour: 10), push = date(day: 8, hour: 8)
        let near = RunWeatherCache(place: place(47.6), forecast: forecast(fetched: date(day: 7, hour: 9)))
        XCTAssertNil(near.placeToFetch(now: now, nextMorningPush: push))
        let far = RunWeatherCache(place: place(48.2), forecast: forecast(fetched: date(day: 7, hour: 9)))
        XCTAssertEqual(far.placeToFetch(now: now, nextMorningPush: push)?.latitude, 48.2)
    }

    // MARK: - The file

    func test_thePlaceIsRounded_andTheFileComesBack() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let exact = WeatherPlace(latitude: 47.497912, longitude: 19.040235, seenAt: date(day: 7, hour: 6))
        XCTAssertEqual(exact.latitude, 47.5, accuracy: 1e-9)
        XCTAssertEqual(exact.longitude, 19.04, accuracy: 1e-9)
        let cache = RunWeatherCache(place: exact, forecast: forecast(fetched: date(day: 7, hour: 6)))
        cache.save(to: folder)
        XCTAssertEqual(RunWeatherCache.load(from: folder), cache)
        RunWeatherCache.erase(in: folder)
        XCTAssertEqual(RunWeatherCache.load(from: folder), RunWeatherCache())
    }
}
