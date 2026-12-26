// VO2MaxForecastTests.swift
// Covers the two eight-week futures: the published rates, who gets which
// comparison, a runner already weeks into a break, and the sentence.

import XCTest
@testable import PaceOff

final class VO2MaxForecastTests: XCTestCase {

    private let today = Date(timeIntervalSince1970: 1_790_000_000)
    private let average = VO2MaxRange(lower: 31.9, upper: 45.0, ages: 40...49)

    private func day(_ daysAgo: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: -daysAgo, to: today)!
    }

    private func readings(_ value: Double, daysAgo: [Int] = [20, 10, 0]) -> [VO2MaxSnapshot] {
        daysAgo.map { VO2MaxSnapshot(date: day($0), value: value) }
    }

    private func runs(_ daysAgo: [Int]) -> [RunRecord] {
        daysAgo.map {
            RunRecord(startDate: day($0), endDate: day($0).addingTimeInterval(1_800), distanceMeters: 5_000, durationSeconds: 1_800)
        }
    }

    private func forecast(_ readings: [VO2MaxSnapshot], runs: [RunRecord], daysOff: Int? = nil,
                          range: VO2MaxRange? = nil) -> VO2MaxForecast? {
        VO2MaxForecast(readings: readings, runs: runs, trainingBreak: TrainingBreak(days: daysOff), range: range, today: today)
    }

    private let everyOtherDay = Array(stride(from: 0, to: 90, by: 2))

    // MARK: - When there's one

    func test_needsThreeReadings_andARecentOne() {
        XCTAssertNil(forecast([], runs: []))
        XCTAssertNil(forecast(readings(38, daysAgo: [5, 0]), runs: []))
        XCTAssertNil(forecast(readings(38, daysAgo: [200, 150, 0]), runs: []))
        XCTAssertNil(forecast(readings(38, daysAgo: [60, 40, 29]), runs: []))
        XCTAssertNotNil(forecast(readings(38, daysAgo: [60, 40, 28]), runs: []))
    }

    // MARK: - Rates

    func test_loss_matchesTheStudies_andLevelsOff() {
        XCTAssertEqual(VO2MaxForecast.Loss.larger.at(day: 0), 0)
        XCTAssertEqual(VO2MaxForecast.Loss.larger.at(day: 21), 0.07, accuracy: 0.0001)
        XCTAssertEqual(VO2MaxForecast.Loss.larger.at(day: 56), 0.16, accuracy: 0.0001)
        XCTAssertEqual(VO2MaxForecast.Loss.larger.at(day: 300), 0.16, accuracy: 0.0001)
        XCTAssertEqual(VO2MaxForecast.Loss.smaller.at(day: 21), 0.0393, accuracy: 0.0001)
        XCTAssertEqual(VO2MaxForecast.Loss.smaller.at(day: 56), 0.0943, accuracy: 0.0001)
    }

    func test_gain_isTheStudiesRange_smallerForARegularRunnerAndALowValue() {
        XCTAssertEqual(VO2MaxForecast.gain(from: 40.8, runsPerWeek: 0).lowerBound, 3.5, accuracy: 0.0001)
        XCTAssertEqual(VO2MaxForecast.gain(from: 55, runsPerWeek: 0).upperBound, 6.3, accuracy: 0.0001)
        XCTAssertEqual(VO2MaxForecast.gain(from: 20.4, runsPerWeek: 0).upperBound, 3.15, accuracy: 0.0001)
        XCTAssertEqual(VO2MaxForecast.gain(from: 45, runsPerWeek: 4).lowerBound, 0.3, accuracy: 0.0001)
        XCTAssertEqual(VO2MaxForecast.gain(from: 45, runsPerWeek: 4).upperBound, 2.1, accuracy: 0.0001)
    }

    // MARK: - Futures

    func test_regularRunner_keepsOnOrStops() throws {
        let result = try XCTUnwrap(forecast(readings(40), runs: runs(everyOtherDay)))
        XCTAssertEqual(result.routine, .regular)
        XCTAssertEqual(result.runningEnd.low, 40.29, accuracy: 0.01)
        XCTAssertEqual(result.runningEnd.high, 42.06, accuracy: 0.01)
        XCTAssertEqual(result.notRunningEnd.low, 33.6, accuracy: 0.01)
        XCTAssertEqual(result.notRunningEnd.high, 36.23, accuracy: 0.01)
        XCTAssertEqual(result.running.count, 2)
        XCTAssertEqual(Calendar.current.dateComponents([.day], from: today, to: result.runningEnd.date).day, 56)
    }

    func test_monthOff_keepsFallingFromTheLastReading() throws {
        let result = try XCTUnwrap(forecast(readings(30.6, daysAgo: [40, 34, 28]),
                                            runs: runs(Array(stride(from: 28, to: 90, by: 3))), daysOff: 28))
        XCTAssertEqual(result.routine, .irregular)
        // The reading, today and week eight.
        XCTAssertEqual(result.notRunning.count, 3)
        XCTAssertEqual(result.notRunning[1].low, 27.91, accuracy: 0.01)
        XCTAssertEqual(result.notRunning[1].high, 29.06, accuracy: 0.01)
        XCTAssertEqual(result.notRunningEnd.low, 25.70, accuracy: 0.01)
        XCTAssertEqual(result.runningEnd.low, 30.53, accuracy: 0.01)
        XCTAssertEqual(result.runningEnd.high, 33.79, accuracy: 0.01)
    }

    func test_longBreak_orASteadyWeeklyRun_hasNothingMoreToLose() throws {
        for (dates, daysOff) in [([], nil), ([85, 82, 80], 80), ([3, 10, 17, 24, 31, 38, 45, 52, 59], nil)] as [([Int], Int?)] {
            let result = try XCTUnwrap(forecast(readings(35), runs: runs(dates), daysOff: daysOff))
            XCTAssertEqual(result.notRunningEnd.middle, 35, accuracy: 0.01)
            // Never narrower than two readings differ.
            XCTAssertEqual(result.notRunningEnd.high - result.notRunningEnd.low, 1.3, accuracy: 0.01)
        }
    }

    func test_oneRunAfterAYearOff_isNotAFitnessToLose() throws {
        let result = try XCTUnwrap(forecast(readings(35), runs: runs([0])))
        XCTAssertEqual(result.notRunningEnd.middle, 35, accuracy: 0.01)
    }

    func test_runningAlwaysEndsHigher() throws {
        for value in stride(from: 18.0, through: 60, by: 6) {
            for gap in 1...12 {
                let dates = Array(stride(from: 0, to: 90, by: gap))
                let result = try XCTUnwrap(forecast(readings(value), runs: runs(dates)))
                XCTAssertGreaterThan(result.runningEnd.middle, result.notRunningEnd.middle, "\(value), every \(gap) days")
                XCTAssertLessThan(result.runningEnd.low, result.runningEnd.high)
                XCTAssertLessThan(result.notRunningEnd.low, result.notRunningEnd.high)
            }
        }
    }

    // MARK: - Sentence

    func test_sentence_namesTheMonthTheAverageRangeComesBack() throws {
        let result = try XCTUnwrap(forecast(readings(30), runs: [], range: average))
        let date = try XCTUnwrap(VO2MaxForecast.crossing(result.running, at: 31.9))
        XCTAssertGreaterThan(date, today)
        XCTAssertLessThan(date, result.runningEnd.date)
        let month = date.formatted(.dateTime.month(.wide))
        XCTAssertEqual(result.sentence, "With three runs a week you could reach the average range around \(month).")
    }

    func test_sentence_promisesLessWhenTheRangeIsFar() throws {
        // 28 plus 2.4 to 4.3: only the top end gets there.
        XCTAssertEqual(try XCTUnwrap(forecast(readings(28), runs: [], range: average)).sentence,
                       "The average range is within reach in eight weeks, if you respond well to training. It may take longer.")
        XCTAssertEqual(try XCTUnwrap(forecast(readings(25), runs: [], range: average)).sentence,
                       "Eight weeks closes part of the gap to the average range. The rest takes longer.")
    }

    func test_sentence_warnsWhenStoppingLeavesTheRange_elseNamesTheGap() throws {
        let near = try XCTUnwrap(forecast(readings(33), runs: runs(everyOtherDay), range: average))
        XCTAssertTrue(near.sentence.hasPrefix("If you stop, you could drop below the average range around "), near.sentence)
        let above = try XCTUnwrap(forecast(readings(50), runs: runs(everyOtherDay), range: average))
        XCTAssertTrue(above.sentence.hasPrefix("The difference between the two is about "), above.sentence)
        let noRange = try XCTUnwrap(forecast(readings(33), runs: runs(everyOtherDay)))
        XCTAssertTrue(noRange.sentence.hasPrefix("The difference between the two is about "), noRange.sentence)
    }
}
