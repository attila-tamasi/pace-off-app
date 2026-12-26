import XCTest

final class RunGuideTests: XCTestCase {

    private func step(_ purpose: WorkoutStep.Purpose, _ meters: Double,
                      pace: ClosedRange<Double>? = nil) -> WorkoutStep {
        WorkoutStep(purpose: purpose, distanceMeters: meters,
                    paceMinSecPerKm: pace?.lowerBound, paceMaxSecPerKm: pace?.upperBound)
    }

    private var intervals: RunGuide {
        let rep = step(.work, 1_000, pace: 275...285)
        let jog = step(.recovery, 400)
        return RunGuide(steps: WorkoutBlocks(
            kind: .threshold, warmUp: step(.warmUp, 2_000),
            blocks: [WorkoutBlock(iterations: 2, steps: [rep, jog]), WorkoutBlock(iterations: 1, steps: [rep])],
            coolDown: step(.coolDown, 1_000)).flattened)
    }

    // MARK: - Position

    func testStepsRunInOrderWithRepeatsWrittenOut() {
        XCTAssertEqual(intervals.steps.map(\.purpose),
                       [.warmUp, .work, .recovery, .work, .recovery, .work, .coolDown])
        XCTAssertEqual(intervals.totalMeters, 6_800)
    }

    func testPositionFollowsTheDistance() {
        XCTAssertEqual(intervals.position(atMeters: 0), .step(index: 0, remainingMeters: 2_000))
        XCTAssertEqual(intervals.position(atMeters: 1_999), .step(index: 0, remainingMeters: 1))
        XCTAssertEqual(intervals.position(atMeters: 2_000), .step(index: 1, remainingMeters: 1_000))
        XCTAssertEqual(intervals.position(atMeters: 3_100), .step(index: 2, remainingMeters: 300))
        XCTAssertEqual(intervals.position(atMeters: 6_800), .complete)
    }

    func testRepsAreCountedOnlyWhenThereAreSeveral() throws {
        let third = try XCTUnwrap(intervals.rep(at: 5))
        XCTAssertEqual(third.number, 3)
        XCTAssertEqual(third.count, 3)
        XCTAssertNil(intervals.rep(at: 0))
        XCTAssertNil(intervals.rep(at: 2))
        XCTAssertNil(intervals.rep(at: 99))
        XCTAssertNil(RunGuide(steps: [step(.work, 8_000)]).rep(at: 0))
    }

    func testWithoutADayOrOnARestDayTheRunIsFree() {
        XCTAssertEqual(RunGuide(day: nil).position(atMeters: 500), .free)
        let rest = WatchDay(computedAt: Date(), kind: .rest, title: "Rest")
        XCTAssertEqual(RunGuide(day: rest).position(atMeters: 500), .free)
    }

    func testADayWithoutStepsIsOneStepAtItsPace() {
        let day = WatchDay(computedAt: Date(), kind: .run, title: "Easy", distanceMeters: 8_000,
                           paceMinSecPerKm: 330, paceMaxSecPerKm: 350)
        XCTAssertEqual(RunGuide(day: day).steps, [step(.work, 8_000, pace: 330...350)])
    }

    // MARK: - Pace

    func testVerdictAllowsTheToleranceOnBothSides() {
        let rep = step(.work, 1_000, pace: 275...285)
        XCTAssertEqual(RunGuide.verdict(secondsPerKm: 269, for: rep), .tooFast)
        XCTAssertEqual(RunGuide.verdict(secondsPerKm: 270, for: rep), .onPace)
        XCTAssertEqual(RunGuide.verdict(secondsPerKm: 290, for: rep), .onPace)
        XCTAssertEqual(RunGuide.verdict(secondsPerKm: 291, for: rep), .tooSlow)
        XCTAssertNil(RunGuide.verdict(secondsPerKm: nil, for: rep))
        XCTAssertNil(RunGuide.verdict(secondsPerKm: 280, for: step(.recovery, 400)))
    }

    func testRollingPaceFollowsTheLastHalfMinute() throws {
        var pace = RollingPace()
        XCTAssertNil(pace.secondsPerKm(at: 0))
        // A minute at 6:00/km, then a minute at 4:00/km.
        for second in stride(from: 0.0, through: 60, by: 5) { pace.add(meters: second / 0.36, at: second) }
        XCTAssertEqual(try XCTUnwrap(pace.secondsPerKm(at: 60)), 360, accuracy: 0.5)
        for second in stride(from: 65.0, through: 120, by: 5) {
            pace.add(meters: 60 / 0.36 + (second - 60) / 0.24, at: second)
        }
        XCTAssertEqual(try XCTUnwrap(pace.secondsPerKm(at: 120)), 240, accuracy: 0.5)
    }

    func testRollingPaceIsEmptyTooEarlyWhenStoppedAndAfterAPause() {
        var pace = RollingPace()
        pace.add(meters: 0, at: 0)
        pace.add(meters: 20, at: 5)
        XCTAssertNil(pace.secondsPerKm(at: 5))
        pace.add(meters: 60, at: 20)
        XCTAssertNotNil(pace.secondsPerKm(at: 20))
        XCTAssertNil(pace.secondsPerKm(at: 40))
        pace.reset()
        XCTAssertNil(pace.secondsPerKm(at: 20))
    }
}
