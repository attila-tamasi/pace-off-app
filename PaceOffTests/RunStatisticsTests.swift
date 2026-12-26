// RunStatisticsTests.swift
// Covers the iPad's statistics: the ranges and their buckets, totals and
// the like-for-like stretch before, trends per run and per month, the two
// years side by side, and the runs list's order and months.

import XCTest
@testable import PaceOff

final class RunStatisticsTests: XCTestCase {

    /// Monday-first weeks in a fixed zone, so the buckets don't depend on
    /// the machine.
    private var cal: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Budapest")!
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 7) -> Date {
        cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func run(_ start: Date, km: Double, secondsPerKm: Double = 330,
                     bpm: Double? = nil, cadence: Double? = nil) -> RunRecord {
        let seconds = secondsPerKm * km
        return RunRecord(startDate: start, endDate: start.addingTimeInterval(seconds),
                         distanceMeters: km * 1000, durationSeconds: seconds,
                         averageHeartRate: bpm, averagePace: km > 0 ? secondsPerKm : nil,
                         averageCadenceSpm: cadence)
    }

    /// Wednesday.
    private var today: Date { date(2026, 6, 17, hour: 12) }

    private func statistics(_ runs: [RunRecord], _ range: StatisticsRange) -> RunStatistics {
        RunStatistics(runs: runs, range: range, today: today, calendar: cal)
    }

    // MARK: - Ranges and buckets

    func test_eachRangeCoversItsWholeBuckets() {
        XCTAssertEqual(statistics([], .month).buckets.count, 30)
        XCTAssertEqual(statistics([], .threeMonths).buckets.count, 13)
        XCTAssertEqual(statistics([], .year).buckets.count, 12)
        XCTAssertEqual(statistics([], .month).start, date(2026, 5, 19, hour: 0))
        XCTAssertEqual(statistics([], .threeMonths).start, date(2026, 3, 23, hour: 0), "The Monday 12 weeks back")
        XCTAssertEqual(statistics([], .year).start, date(2025, 7, 1, hour: 0))
    }

    func test_all_startsAtTheFirstRunsMonth() {
        let stats = statistics([run(date(2024, 11, 20), km: 5), run(date(2026, 6, 1), km: 8)], .all)
        XCTAssertEqual(stats.start, date(2024, 11, 1, hour: 0))
        XCTAssertEqual(stats.buckets.count, 20)
        XCTAssertEqual(stats.totals.runCount, 2)
        XCTAssertNil(stats.previous)
    }

    func test_runsAddUpInTheirBucket_andEmptyOnesStay() {
        let stats = statistics([run(date(2026, 6, 15), km: 5), run(date(2026, 6, 16), km: 7),
                                run(date(2026, 6, 3), km: 10)], .threeMonths)
        XCTAssertEqual(stats.buckets.suffix(3).map(\.meters), [10_000, 0, 12_000])
        XCTAssertEqual(stats.buckets.suffix(3).map(\.runCount), [1, 0, 2])
    }

    func test_aRunInTheFutureIsLeftOut() {
        XCTAssertEqual(statistics([run(date(2026, 6, 18), km: 5)], .month).totals.runCount, 0)
    }

    // MARK: - Totals

    func test_averagePaceIsTimeOverDistance() throws {
        let stats = statistics([run(date(2026, 6, 10), km: 10, secondsPerKm: 360),
                                run(date(2026, 6, 12), km: 5, secondsPerKm: 300),
                                run(date(2026, 6, 13), km: 0)], .month)
        XCTAssertEqual(try XCTUnwrap(stats.totals.secondsPerKm), 340, accuracy: 0.001)
        XCTAssertEqual(stats.totals.longestMeters, 10_000)
        XCTAssertEqual(stats.totals.runCount, 3)
    }

    func test_noRuns_noPace() {
        XCTAssertNil(statistics([], .month).totals.secondsPerKm)
    }

    func test_previousStretchStopsAtTheSamePoint() {
        // The previous twelve months run to 17 June 2025 at noon: the run on
        // the 20th comes after that point and belongs to neither.
        let stats = statistics([run(date(2025, 6, 16), km: 6), run(date(2025, 6, 20), km: 30),
                                run(date(2026, 6, 1), km: 9)], .year)
        XCTAssertEqual(stats.previous?.meters, 6_000)
        XCTAssertEqual(stats.totals.meters, 9_000)
    }

    func test_noPreviousStretch_beforeTheFirstRun() {
        XCTAssertNil(statistics([run(date(2026, 6, 1), km: 9)], .month).previous)
        // Running for longer, but not in that stretch: a real zero.
        XCTAssertEqual(statistics([run(date(2025, 1, 1), km: 9)], .month).previous?.runCount, 0)
    }

    func test_change() throws {
        XCTAssertEqual(try XCTUnwrap(RunStatistics.change(from: 50, to: 56)), 0.12, accuracy: 0.0001)
        XCTAssertNil(RunStatistics.change(from: 0, to: 5))
        XCTAssertNil(RunStatistics.change(from: nil, to: 5))
    }

    // MARK: - Trends

    func test_trendsHaveAPointPerRun_andSkipRunsWithoutTheReading() {
        let stats = statistics([run(date(2026, 6, 10), km: 5, bpm: 150), run(date(2026, 6, 12), km: 5, cadence: 170)], .month)
        XCTAssertEqual(stats.pace.count, 2)
        XCTAssertEqual(stats.heartRate.map(\.value), [150])
        XCTAssertEqual(stats.cadence.map(\.value), [170])
    }

    func test_overAYear_trendsHaveAPointPerMonth_weightedByTime() {
        let stats = statistics([run(date(2026, 5, 2), km: 5, secondsPerKm: 300, bpm: 160),
                                run(date(2026, 5, 9), km: 15, secondsPerKm: 300, bpm: 140),
                                run(date(2026, 6, 2), km: 5, bpm: 150)], .year)
        XCTAssertEqual(stats.heartRate.count, 2)
        XCTAssertEqual(stats.heartRate[0].value, 145, accuracy: 0.001)
        XCTAssertEqual(stats.heartRate[0].date, date(2026, 5, 1, hour: 0))
    }

    func test_readingsAreAveragedPerDayWeekOrMonth() {
        let samples = [(date: date(2026, 6, 15), value: 50.0), (date: date(2026, 6, 15, hour: 9), value: 54.0),
                       (date: date(2026, 6, 16), value: 58.0), (date: date(2020, 1, 1), value: 90.0)]
        func values(_ range: StatisticsRange, start: Date) -> [Double] {
            RunStatistics.means(samples, range: range, start: start, today: today, calendar: cal).map(\.value)
        }
        XCTAssertEqual(values(.month, start: date(2026, 5, 19)), [52, 58])
        XCTAssertEqual(values(.year, start: date(2025, 7, 1)), [54])
        XCTAssertEqual(values(.all, start: date(2026, 1, 1)), [54])
    }

    // MARK: - Two years

    func test_yearsShareAnAxis_andCompareToTheSameDay() {
        let years = statistics([run(date(2025, 3, 1), km: 10), run(date(2025, 9, 1), km: 20),
                                run(date(2026, 3, 1), km: 12), run(date(2026, 3, 1, hour: 18), km: 3)], .month).years
        XCTAssertEqual(years.metersThisYear, 15_000)
        XCTAssertEqual(years.metersLastYearToDate, 10_000)
        XCTAssertEqual(years.thisYear.map(\.value), [0, 15_000, 15_000])
        XCTAssertEqual(years.thisYear.last?.date, date(2026, 6, 17, hour: 0))
        XCTAssertEqual(years.lastYear.map(\.value), [0, 10_000, 30_000, 30_000])
        XCTAssertEqual(years.lastYear[1].date, date(2026, 3, 1, hour: 0), "Moved onto this year's calendar")
        XCTAssertEqual(years.lastYear.last?.date, date(2026, 12, 31, hour: 0))
    }

    func test_leapYearsLastDayStaysInAShorterYear() {
        let years = RunStatistics(runs: [run(date(2024, 12, 31), km: 5)], range: .month,
                                  today: date(2025, 6, 1), calendar: cal).years
        XCTAssertEqual(years.lastYear.last?.date, date(2025, 12, 31, hour: 0))
        XCTAssertEqual(years.lastYear.last?.value, 5_000)
    }

    func test_noRunLastYear_noComparison() {
        let years = statistics([run(date(2026, 3, 1), km: 12)], .month).years
        XCTAssertNil(years.metersLastYearToDate)
        XCTAssertTrue(years.lastYear.isEmpty)
    }

    // MARK: - Pace axis

    func test_paceTicks_areRoundAndHoldEveryValue() {
        XCTAssertEqual(RunStatistics.paceTicks([512, 569]), [510, 525, 540, 555, 570])
        XCTAssertEqual(RunStatistics.paceTicks([330, 451]), [300, 360, 420, 480])
    }

    func test_paceTicks_oneValueOnAStep_stillSpansARange() {
        XCTAssertEqual(RunStatistics.paceTicks([300]), [300, 305])
    }

    func test_paceTicks_noValues_none() {
        XCTAssertEqual(RunStatistics.paceTicks([]), [])
    }

    // MARK: - The runs list

    func test_listOrders() {
        let a = run(date(2026, 6, 1), km: 5, secondsPerKm: 300)
        let b = run(date(2026, 6, 2), km: 12, secondsPerKm: 360)
        let noPace = run(date(2026, 6, 3), km: 0)
        XCTAssertEqual(RunListOrder.newest.sorted([a, b, noPace]).map(\.id), [noPace.id, b.id, a.id])
        XCTAssertEqual(RunListOrder.longest.sorted([a, b, noPace]).map(\.id), [b.id, a.id, noPace.id])
        XCTAssertEqual(RunListOrder.fastest.sorted([b, a, noPace]).map(\.id), [a.id, b.id])
    }

    func test_months_newestFirst_withTotals() {
        let months = RunMonth.months([run(date(2026, 5, 1), km: 5), run(date(2026, 6, 1), km: 5), run(date(2026, 6, 9), km: 7)],
                                     calendar: cal)
        XCTAssertEqual(months.map(\.meters), [12_000, 5_000])
        XCTAssertEqual(months.first?.runs.map(\.distanceKm), [7, 5])
    }
}
