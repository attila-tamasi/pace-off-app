// VO2MaxStandingTests.swift
// Covers where a VO₂ max stands for an age and sex, when a drop from the
// runner's best month is worth telling, and the steps to raise it.

import XCTest
@testable import PaceOff

final class VO2MaxStandingTests: XCTestCase {

    private let today = Date(timeIntervalSince1970: 1_790_000_000)

    private func readings(_ values: [(daysAgo: Int, value: Double)]) -> [VO2MaxSnapshot] {
        values.map { VO2MaxSnapshot(date: today.addingTimeInterval(-Double($0.daysAgo) * 86_400), value: $0.value) }
    }

    // MARK: - Range

    func test_range_followsAgeAndSex() {
        XCTAssertEqual(VO2MaxRange.average(age: 44, sex: .male), VO2MaxRange(lower: 31.9, upper: 45.0, ages: 40...49))
        XCTAssertEqual(VO2MaxRange.average(age: 20, sex: .female), VO2MaxRange(lower: 30.5, upper: 44.7, ages: 20...29))
        XCTAssertEqual(VO2MaxRange.average(age: 79, sex: .female), VO2MaxRange(lower: 15.6, upper: 20.8, ages: 70...79))
        XCTAssertNil(VO2MaxRange.average(age: 19, sex: .male))
        XCTAssertNil(VO2MaxRange.average(age: 80, sex: .male))
    }

    func test_ranges_fallWithAge_andAreInOrder() {
        for sex in ReferenceSex.allCases {
            let ranges = stride(from: 25, through: 75, by: 10).compactMap { VO2MaxRange.average(age: $0, sex: sex) }
            XCTAssertEqual(ranges.count, 6)
            for range in ranges { XCTAssertLessThan(range.lower, range.upper) }
            for (younger, older) in zip(ranges, ranges.dropFirst()) {
                XCTAssertGreaterThan(younger.lower, older.lower)
                XCTAssertGreaterThan(younger.upper, older.upper)
            }
        }
    }

    // MARK: - Standing

    func test_position_belowInAndAbove() throws {
        func position(_ value: Double) -> VO2MaxStanding.Position? {
            VO2MaxStanding(value: value, age: 44, sex: .male)?.position
        }
        XCTAssertEqual(position(31.8), .below)
        XCTAssertEqual(position(31.9), .average)
        XCTAssertEqual(position(45.0), .average)
        XCTAssertEqual(position(45.1), .above)
        // Judged as shown: 31.86 reads 31.9.
        XCTAssertEqual(position(31.86), .average)

        let below = try XCTUnwrap(VO2MaxStanding(value: 30.6, age: 44, sex: .male))
        XCTAssertEqual(try XCTUnwrap(below.pointsToNext), 1.3, accuracy: 0.001)
        XCTAssertNil(VO2MaxStanding(value: 50, age: 44, sex: .male)?.pointsToNext)
    }

    func test_standing_needsAgeAndSex() {
        XCTAssertNil(VO2MaxStanding(value: 40, age: nil, sex: .male))
        XCTAssertNil(VO2MaxStanding(value: 40, age: 44, sex: nil))
        XCTAssertNil(VO2MaxStanding(value: nil, age: 44, sex: .male))
    }

    func test_barFraction_putsTheRangeInTheMiddleHalf_andStaysOnTheBar() throws {
        func fraction(_ value: Double) throws -> Double {
            try XCTUnwrap(VO2MaxStanding(value: value, age: 44, sex: .male)).barFraction
        }
        XCTAssertEqual(try fraction(31.9), 0.25, accuracy: 0.001)
        XCTAssertEqual(try fraction(45.0), 0.75, accuracy: 0.001)
        XCTAssertEqual(try fraction(10), 0.03)
        XCTAssertEqual(try fraction(80), 0.97)
    }

    // MARK: - Drop

    func test_drop_fromTheBestMonth() throws {
        let drop = try XCTUnwrap(VO2MaxDrop.find(in: readings([
            (120, 36.0), (110, 38.0), (100, 38.2), (90, 38.1), (40, 35.0), (20, 34.2), (10, 33.9), (2, 33.6),
        ])))
        XCTAssertEqual(drop.best, 38.15, accuracy: 0.001)
        XCTAssertEqual(drop.current, 33.9, accuracy: 0.001)
        XCTAssertEqual(drop.points, 4.25, accuracy: 0.001)
    }

    func test_noDrop_forWobble_oneSpike_orARisingLine() {
        XCTAssertNil(VO2MaxDrop.find(in: readings([(80, 38.0), (70, 38.4), (20, 37.4), (10, 37.0), (1, 37.2)])))
        // One high reading alone isn't a best month.
        XCTAssertNil(VO2MaxDrop.find(in: readings([(80, 44.0), (30, 37.4), (20, 37.4), (10, 37.0), (1, 37.2)])))
        XCTAssertNil(VO2MaxDrop.find(in: readings([(80, 34.0), (70, 34.4), (20, 36.4), (10, 37.0), (1, 37.2)])))
        XCTAssertNil(VO2MaxDrop.find(in: []))
        XCTAssertNil(VO2MaxDrop.find(in: readings([(1, 37.2)])))
    }

    // MARK: - Steps

    func test_steps_startEasyAfterABreak_andAddTheHardRunLater() {
        let steps = VO2MaxStep.steps(position: .below, runsPerWeek: 0, trainingBreak: TrainingBreak(days: 23), hasPlan: false)
        XCTAssertEqual(steps.map(\.title), ["Start again, easy", "After a month, make one run a week hard", "Give it a few months"])
    }

    func test_steps_forARegularRunner_andOneWithAPlan() {
        XCTAssertEqual(VO2MaxStep.steps(position: .average, runsPerWeek: 3, trainingBreak: nil, hasPlan: false).map(\.title),
                       ["Keep running every week", "Make one run a week hard", "Give it a few months"])
        XCTAssertEqual(VO2MaxStep.steps(position: .below, runsPerWeek: 1.5, trainingBreak: nil, hasPlan: true).map(\.title),
                       ["Run three times a week", "Follow your plan's hard days", "Give it a few months"])
    }

    func test_runsPerWeek_countsFourWeeks() {
        let runs = [40, 27, 20, 13, 6, 5, 1].map { daysAgo -> RunRecord in
            let start = today.addingTimeInterval(-Double(daysAgo) * 86_400)
            return RunRecord(startDate: start, endDate: start.addingTimeInterval(1_800), distanceMeters: 5_000, durationSeconds: 1_800)
        }
        XCTAssertEqual(VO2MaxStep.runsPerWeek(runs, today: today), 1.5)
    }
}
