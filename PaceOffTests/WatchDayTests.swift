import XCTest

final class WatchDayTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_798_300_800)
    private var defaults: UserDefaults!
    private let suite = "WatchDayTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func planStatus(_ workout: Workout, strength: StrengthSession? = nil) -> PlanDayStatus {
        PlanDayStatus(workout: workout, isCompleted: false, strength: strength)
    }

    private func threshold(km: Double = 9) -> Workout {
        Workout(kind: .threshold, distanceMeters: km * 1000, paceMinSecPerKm: 275, paceMaxSecPerKm: 285)
    }

    private func prescription(_ workout: Workout, readiness: ReadinessLevel? = .green,
                              strength: StrengthSession? = nil, ranMeters: Double = 0,
                              unwell: Bool = false) throws -> DayPrescription {
        try XCTUnwrap(DayPrescription.make(planStatus: planStatus(workout, strength: strength),
                                           readiness: readiness, target: nil, easyPace: 330...350,
                                           longestRunTodayMeters: ranMeters, unwell: unwell))
    }

    private var plan: TrainingPlan {
        TrainingPlan(goal: .halfMarathon, tier: .medium, longRunDay: .sunday, weeks: [],
                     vdot: 48, usedBeginnerDefault: false)
    }

    private func day(_ prescription: DayPrescription, plan: TrainingPlan? = nil,
                     strengthDone: Bool = false, units: UnitFormatter = .metric) -> WatchDay {
        WatchDay(prescription: prescription, plan: plan, strengthDone: strengthDone, voiceLine: "Go.",
                 readiness: nil, units: units, now: now)
    }

    // MARK: - Built from the prescription

    func testPlanRunKeepsItsDistancePaceAndSteps() throws {
        let day = day(try prescription(threshold()), plan: plan)
        XCTAssertEqual(day.kind, .run)
        XCTAssertEqual(day.title, "Threshold")
        XCTAssertEqual(day.distanceMeters, 9_000)
        XCTAssertEqual(day.paceText(in: .metric), "4:35–4:45/km")
        XCTAssertEqual(try XCTUnwrap(day.blocks).distanceMeters, 9_000, accuracy: 50)
        XCTAssertGreaterThan(try XCTUnwrap(day.blocks).flattened.count, 1)
        XCTAssertFalse(day.isDone)
        XCTAssertTrue(day.notes.isEmpty)
    }

    func testRedDaySendsTheEasedRunAndSaysWhy() throws {
        let day = day(try prescription(threshold(), readiness: .red), plan: plan)
        XCTAssertEqual(day.title, "Easy")
        XCTAssertEqual(day.distanceMeters, 5_400)
        XCTAssertEqual(try XCTUnwrap(day.blocks).flattened.count, 1)
        XCTAssertEqual(day.notes, ["Readiness is red, so today's run is cut to an easy one"])
    }

    func testRestStrengthAndUnwellHaveNoRun() throws {
        XCTAssertEqual(day(try prescription(.rest)).title, "Rest")
        XCTAssertFalse(day(try prescription(.rest)).isRunDay)

        let session = StrengthSession(equipment: .kettlebell, minutes: 35, notes: "")
        let strength = try prescription(.rest, strength: session)
        XCTAssertEqual(day(strength).kind, .strength)
        XCTAssertEqual(day(strength).strengthSummary, session.summary)
        XCTAssertFalse(day(strength).isDone)
        XCTAssertTrue(day(strength, strengthDone: true).isDone)

        let unwell = day(try prescription(threshold(), unwell: true), plan: plan)
        XCTAssertEqual(unwell.kind, .rest)
        XCTAssertNil(unwell.blocks)
        XCTAssertEqual(unwell.notes.count, 1)
    }

    func testDailyTargetHasNoStepsAndItsOwnCompletionShare() throws {
        let target = RunTarget(distanceMeters: 7_700, tone: .firm, daysSinceLastRun: 1, vo2MaxSlope: nil,
                               baselineMeters: 7_200, ceilingClamped: false, fatigueGuardActive: false)
        let made = try XCTUnwrap(DayPrescription.make(planStatus: nil, readiness: nil, target: target, easyPace: nil))
        let day = day(made)
        XCTAssertEqual(day.distanceMeters, 8_000)
        XCTAssertNil(day.blocks)
        XCTAssertNil(day.paceText(in: .metric))
        XCTAssertFalse(day.isMet(byRunMeters: 7_500))
        XCTAssertTrue(day.isMet(byRunMeters: 7_600))
    }

    // MARK: - Reading it

    func testADayFromYesterdayIsNotToday() throws {
        let day = day(try prescription(threshold()))
        XCTAssertNotNil(day.asOf(now))
        XCTAssertNil(day.asOf(now.addingTimeInterval(86_400)))
    }

    func testARunOnTheWatchFinishesTheDayBeforeThePhoneKnows() throws {
        let day = day(try prescription(threshold()))
        func run(_ meters: Double, at start: Date) -> RunRecord {
            RunRecord(startDate: start, endDate: start.addingTimeInterval(3_000),
                      distanceMeters: meters, durationSeconds: 3_000)
        }
        XCTAssertFalse(day.isDone(lastWatchRun: nil))
        XCTAssertFalse(day.isDone(lastWatchRun: run(3_000, at: now)))
        XCTAssertTrue(day.isDone(lastWatchRun: run(8_000, at: now)))
        XCTAssertFalse(day.isDone(lastWatchRun: run(8_000, at: now.addingTimeInterval(-86_400))))
        XCTAssertTrue(self.day(try prescription(threshold(), ranMeters: 9_000)).isDone(lastWatchRun: nil))
    }

    // MARK: - Between the devices

    func testContextRoundTrip() throws {
        let day = day(try prescription(threshold()), plan: plan)
        XCTAssertEqual(WatchDay.message(from: WatchDay.context(for: .day(day))), .day(day))
        XCTAssertEqual(WatchDay.message(from: WatchDay.context(for: .erase)), .erase)
        XCTAssertNil(WatchDay.message(from: [:]))
        XCTAssertNil(WatchDay.message(from: ["day": Data("junk".utf8)]))
    }

    func testSavingKeepsTheDayTheUnitAndTheLastRunUntilErased() throws {
        let miles = UnitFormatter(unit: .miles, locale: Locale(identifier: "en_US_POSIX"))
        let day = day(try prescription(threshold()), units: miles)
        day.save(to: defaults)
        let run = RunRecord(startDate: now, endDate: now, distanceMeters: 5_000, durationSeconds: 1_500)
        WatchDay.saveLastRun(run, to: defaults)
        XCTAssertEqual(WatchDay.load(from: defaults), day)
        XCTAssertEqual(WatchDay.loadLastRun(from: defaults), run)
        XCTAssertEqual(DistanceUnit.current(in: defaults), .miles)

        AppGroup.eraseAll(defaults: defaults, containerURL: nil)
        XCTAssertNil(WatchDay.load(from: defaults))
        XCTAssertNil(WatchDay.loadLastRun(from: defaults))
    }
}
