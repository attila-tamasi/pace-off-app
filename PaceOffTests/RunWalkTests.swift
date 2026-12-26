// RunWalkTests.swift
// The two run and walk plans: the nine weeks, where "Back to running"
// begins, moving on by sessions done and not by the calendar, repeating a
// week, going back after a break, and the timed session on every surface.

import XCTest

final class RunWalkTests: XCTestCase {

    private let cal = Calendar.current

    /// Monday, 5 January 2026, plus `offset` days.
    private func day(_ offset: Int, hour: Int = 0) -> Date {
        let monday = cal.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: hour))!
        return cal.date(byAdding: .day, value: offset, to: monday)!
    }

    private func run(_ offset: Int, minutes: Double) -> RunRecord {
        let start = day(offset, hour: 7)
        return RunRecord(startDate: start, endDate: start.addingTimeInterval(minutes * 60),
                         distanceMeters: minutes * 110, durationSeconds: minutes * 60)
    }

    /// Sessions on Tuesday, Thursday and Sunday.
    private func plan(_ goal: RunWalkGoal = .startRunning, longest: Double? = nil) -> TrainingPlan {
        RunWalkPlanner.plan(goal, anchor: .sunday, longestRunSeconds: longest, today: day(0))
    }

    private func target() -> RunTarget {
        RunTarget(distanceMeters: 3_000, tone: .restart, daysSinceLastRun: 3, vo2MaxSlope: nil,
                  baselineMeters: 3_000, ceilingClamped: false, fatigueGuardActive: false,
                  capMeters: 4_200, computedAt: day(1, hour: 7))
    }

    /// Tuesday's prescription in week 2 (6 × 90 s run, 2 min walk).
    private func prescription(readiness: ReadinessLevel? = .green, ranMinutes: Double = 0, daysOff: Int? = nil,
                              cap: Double? = nil, unwell: Bool = false, minimum: Bool = false) throws -> DayPrescription {
        let workout = Workout(RunWalkPlanner.weeks[1])
        return try XCTUnwrap(DayPrescription.make(
            planStatus: PlanDayStatus(workout: workout, isCompleted: false), readiness: readiness,
            target: target(), easyPace: nil, longestRunTodayMeters: ranMinutes * 110, singleRunCapMeters: cap,
            unwell: unwell, daysOff: daysOff, minimumChosen: minimum, longestRunTodaySeconds: ranMinutes * 60))
    }

    // MARK: - The weeks

    func testTheWeeksClimbGentlyToThirtyMinutes() {
        let weeks = RunWalkPlanner.weeks
        XCTAssertEqual(weeks.count, 9)
        XCTAssertEqual(weeks.first?.runSeconds, 60)
        XCTAssertEqual(weeks.last?.runs, 1)
        XCTAssertEqual(weeks.last?.runSeconds, 1_800)
        for (a, b) in zip(weeks, weeks.dropFirst()) {
            XCTAssertGreaterThanOrEqual(b.runningSeconds, a.runningSeconds)
            XCTAssertLessThanOrEqual(Double(b.runningSeconds), Double(a.runningSeconds) * 1.34)
            XCTAssertGreaterThan(b.runSeconds, a.runSeconds)
        }
        XCTAssertTrue(weeks.allSatisfy { $0.totalSeconds % 60 == 0 && $0.totalSeconds <= 2_400 })
    }

    func testThreeEqualSessionsAWeekWithADayOffBetween() {
        for anchor in Weekday.allCases {
            let days = RunWalkPlanner.sessionDays(anchor: anchor).map(\.rawValue)
            XCTAssertEqual(days.count, 3)
            XCTAssertTrue(days.contains(anchor.rawValue))
            XCTAssertTrue(days.allSatisfy { !days.contains(($0 + 1) % 7) }, "\(anchor)")
        }
        for week in plan().weeks {
            XCTAssertEqual(week.runCount, 3)
            XCTAssertEqual(Set(week.days.compactMap(\.workout.runWalk?.runSeconds)).count, 1)
        }
    }

    func testStartRunningAlwaysBeginsAtWeekOne() {
        XCTAssertEqual(plan(longest: 3_600).runWalkWeek, 0)
    }

    func testBackToRunningBeginsFromTheLongestRecentRun() {
        func start(_ minutes: Double?) -> Int {
            RunWalkPlanner.startWeek(.backToRunning, longestRunSeconds: minutes.map { $0 * 60 })
        }
        XCTAssertEqual(start(nil), 0)
        XCTAssertEqual(start(0), 0)
        XCTAssertEqual(start(10), 0)
        XCTAssertEqual(start(24), 2)
        XCTAssertEqual(start(30), 3)
        XCTAssertEqual(start(40), 5)
        XCTAssertEqual(start(120), 5, "At least four weeks remain")
        XCTAssertEqual(plan(.backToRunning, longest: 1_800).runWalkWeek, 3)
    }

    func testOnlyTheLastNinetyDaysCount() {
        let runs = [run(-100, minutes: 60), run(-60, minutes: 25)]
        XCTAssertEqual(RunWalkPlanner.longestRunSeconds(in: runs, today: day(0)), 1_500)
        XCTAssertEqual(RunWalkPlanner.longestRunSeconds(in: [], today: day(0)), 0)
    }

    func testWhoIsPointedToThesePlans() {
        func suggestion(_ runs: [RunRecord], last: Date? = nil) -> RunWalkGoal? {
            RunWalkPlanner.suggestion(runs: runs, lastRunBeforeToday: last, today: day(0, hour: 12))
        }
        XCTAssertEqual(suggestion([]), .startRunning)
        XCTAssertEqual(suggestion([], last: day(-200)), .backToRunning)
        XCTAssertEqual(suggestion([run(-28, minutes: 30)]), .backToRunning)
        XCTAssertNil(suggestion([run(-27, minutes: 30)]))
        XCTAssertNil(suggestion([run(-60, minutes: 30), run(0, minutes: 20)]))
    }

    // MARK: - Moving on

    private func advanced(_ plan: TrainingPlan, _ runs: [RunRecord], on offset: Int) -> TrainingPlan {
        plan.advancingRunWalk(runs: runs, lastRunBeforeToday: nil, today: day(offset, hour: 20)) ?? plan
    }

    func testTheWeekEndsWithItsThirdSession() {
        let runs = [run(1, minutes: 26), run(3, minutes: 26), run(6, minutes: 26)]
        let two = advanced(plan(), Array(runs.prefix(2)), on: 5)
        XCTAssertEqual(two.runWalkWeek, 0)
        XCTAssertEqual(two.runWalkDaysDone(runs: runs, today: day(5)).count, 2)

        let three = advanced(plan(), runs, on: 6)
        XCTAssertEqual(three.runWalkWeek, 1)
        XCTAssertEqual(three.currentWeekIndex(today: day(6)), 0, "Today still shows the session just done")
        XCTAssertEqual(three.currentWeekIndex(today: day(7)), 1)
        XCTAssertNil(three.advancingRunWalk(runs: runs, lastRunBeforeToday: nil, today: day(6)), "Nothing more to do")
    }

    func testTheCalendarNeverMovesThePlanOn() {
        let runs = [run(1, minutes: 26), run(10, minutes: 26)]
        let later = advanced(plan(), runs, on: 15)
        XCTAssertEqual(later.runWalkWeek, 0)
        XCTAssertEqual(later.todayDay(today: day(15))?.workout.runWalk, RunWalkPlanner.weeks[0])
        XCTAssertEqual(later.runWalkDaysDone(runs: runs, today: day(15)).count, 2)
    }

    func testAShortRunAndASecondOneTheSameDayDontCount() {
        let runs = [run(1, minutes: 26), run(1, minutes: 26), run(3, minutes: 10), run(6, minutes: 26)]
        XCTAssertEqual(plan().runWalkDaysDone(runs: runs, today: day(6)).count, 2)
    }

    func testSeveralWeeksCatchUpAtOnce() {
        let runs = [1, 3, 6, 8, 10, 13].map { run($0, minutes: 30) }
        let plan = advanced(plan(), runs, on: 14)
        XCTAssertEqual(plan.runWalkWeek, 2)
        XCTAssertEqual(plan.currentWeekIndex(today: day(8)), 1, "Past days keep their week")
    }

    func testFinishing() {
        let runs = (0..<9).flatMap { w in [1, 3, 6].map { run(w * 7 + $0, minutes: 40) } }
        let finished = advanced(plan(), runs, on: 62)
        XCTAssertTrue(finished.isRunWalkFinished)
        XCTAssertNil(finished.runWalkWeek)
        XCTAssertNil(finished.todayDay(today: day(63)))
        XCTAssertNil(finished.advancingRunWalk(runs: runs, lastRunBeforeToday: nil, today: day(120)))
    }

    // MARK: - Repeating and going back

    func testRepeatingAWeekStartsItsCountAgain() throws {
        let runs = [run(1, minutes: 26), run(3, minutes: 26)]
        let again = try XCTUnwrap(plan().movingRunWalk(toWeek: 0, runs: runs, today: day(4)))
        XCTAssertEqual(again.runWalkWeek, 0)
        XCTAssertEqual(again.runWalkDaysDone(runs: runs, today: day(4)).count, 0)
        XCTAssertNil(again.advancingRunWalk(runs: runs + [run(6, minutes: 26)], lastRunBeforeToday: nil, today: day(6)))
    }

    func testRepeatingTheWeekJustFinished() throws {
        let runs = [run(1, minutes: 26), run(3, minutes: 26), run(6, minutes: 26)]
        let again = try XCTUnwrap(advanced(plan(), runs, on: 6).movingRunWalk(toWeek: 0, runs: runs, today: day(6)))
        XCTAssertEqual(again.runWalkWeek, 0)
        XCTAssertEqual(again.runWalkDaysDone(runs: runs, today: day(6)).count, 3, "Today's session stays done")
        XCTAssertEqual(again.runWalkDaysDone(runs: runs, today: day(7)).count, 0)
        XCTAssertNil(again.advancingRunWalk(runs: runs, lastRunBeforeToday: nil, today: day(8)))
    }

    func testABreakTakesThePlanBackAWeekForEachWeekAway() {
        let start = plan(.backToRunning, longest: 2_400) // week 6
        let runs = [run(1, minutes: 33)]
        XCTAssertNil(start.advancingRunWalk(runs: runs, lastRunBeforeToday: nil, today: day(14)), "13 days")
        let back = advanced(start, runs, on: 22)
        XCTAssertEqual(back.runWalkWeek, 2, "Three weeks away")
        XCTAssertEqual(back.runWalk?.stages.last?.afterBreak, true)
        XCTAssertNil(back.advancingRunWalk(runs: runs, lastRunBeforeToday: nil, today: day(23)), "Once per break")
        XCTAssertEqual(advanced(start, runs, on: 200).runWalkWeek, 0)
    }

    func testNoStepBackWhenThePlanJustBeganOrHealthHoldsNothing() {
        let start = plan(.backToRunning, longest: 2_400)
        XCTAssertNil(start.advancingRunWalk(runs: [run(-60, minutes: 40)], lastRunBeforeToday: nil, today: day(0)))
        XCTAssertNil(start.advancingRunWalk(runs: [], lastRunBeforeToday: nil, today: day(60)))
    }

    // MARK: - The day

    func testTheDayAsksForTime() throws {
        let d = try prescription()
        XCTAssertEqual(d.minutes, 29)
        XCTAssertNil(d.distanceText)
        XCTAssertEqual(d.summary, "29 min · 6 × 90 s run, 2 min walk")
        XCTAssertNil(d.adjustment)
        XCTAssertTrue(d.canBeMinimum)
        XCTAssertFalse(d.isDone)
        XCTAssertEqual(RunWalkPlanner.weeks[6].summary, "30 min · 20 min run")
    }

    func testDoneWithoutTheWarmUpAndCoolDownRecorded() throws {
        XCTAssertTrue(try prescription(ranMinutes: 19).isDone)
        XCTAssertFalse(try prescription(ranMinutes: 15).isDone)
        XCTAssertTrue(try prescription().isMet(by: run(1, minutes: 19)))
        let workout = Workout(RunWalkPlanner.weeks[1])
        let week = TrainingWeek(index: 1, days: Weekday.allCases.map { TrainingDay(weekday: $0, workout: workout) })
        let plan = TrainingPlan(goal: .fiveK, tier: .easy, longRunDay: .sunday, weeks: [week], vdot: 38,
                                usedBeginnerDefault: true, createdAt: day(0))
        let reconciler = TrainingPlanReconciler()
        XCTAssertTrue(reconciler.todayStatus(plan: plan, runs: [run(1, minutes: 19)], today: day(1, hour: 9)).isCompleted)
        XCTAssertFalse(reconciler.todayStatus(plan: plan, runs: [run(1, minutes: 12)], today: day(1, hour: 9)).isCompleted)
    }

    func testReadinessTheBreakAndTheCap() throws {
        let red = try prescription(readiness: .red)
        XCTAssertEqual(red.runWalk?.runs, 3)
        XCTAssertEqual(red.adjustment, .cutForRed)
        XCTAssertEqual(red.adjustmentNote, "Readiness is red, so today's session is shorter")
        XCTAssertFalse(red.canBeMinimum)
        XCTAssertEqual(RunWalkPlanner.weeks[7].cut(to: 0.6).runSeconds, 900)
        XCTAssertNil(try prescription(readiness: .yellow).adjustment)
        // No recent run to measure a cap from, and the plan steps back itself.
        let afterBreak = try prescription(daysOff: 40, cap: 500)
        XCTAssertEqual(afterBreak.runWalk, RunWalkPlanner.weeks[1])
        XCTAssertNil(afterBreak.cappedAtMeters)
        XCTAssertEqual(try prescription(unwell: true).kind, .rest)
    }

    func testTheTenMinuteMinimumReplacesTheSession() throws {
        let d = try prescription(ranMinutes: 10, minimum: true)
        XCTAssertEqual(d.summary, "10 min easy")
        XCTAssertNil(d.runWalk)
        XCTAssertTrue(d.isDone)
        XCTAssertTrue(plan().runWalkDaysDone(runs: [run(1, minutes: 10)], today: day(1)).isEmpty,
                      "The day counts, the plan waits")
    }

    // MARK: - Where it shows

    func testVoicePushAndWidget() throws {
        let d = try prescription()
        let status = PlanDayStatus(workout: d.planWorkout, isCompleted: false)
        let state = VoiceState(target: target(), yesterday: nil, currentStreak: 0, planStatus: status, prescription: d)
        XCTAssertEqual(state, .runWalk("6 × 90 s run, 2 min walk"))

        // Wednesday passed without a run: still no "last call".
        let pushes = DailyPushPlanner().pushes(for: .init(
            now: day(3, hour: 6), body: "voice", runs: [], plan: plan(), planStatus: status, prescription: d,
            daysSinceLastRun: 3))
        XCTAssertEqual(pushes.first?.body, "Today's plan: 29 min · 6 × 90 s run, 2 min walk.")
        XCTAssertFalse(pushes.contains { $0.slot == .evening })
        XCTAssertTrue(pushes.contains { $0.slot == .afternoon && $0.offersMinimum })

        let widget = WidgetCache(target: target(), voiceLine: "", runCompletedToday: false,
                                 planStatus: status, prescription: d)
        XCTAssertEqual(widget.goal(in: .metric)?.number, "29")
        XCTAssertEqual(widget.planSummary, "29 min · 6 × 90 s run, 2 min walk")
        XCTAssertEqual(SiriAnswer.runToday(widget, now: day(1, hour: 9)), "Today's run: 29 min · 6 × 90 s run, 2 min walk.")
    }

    func testTheWatchRunsTheStepsByTime() throws {
        let d = try prescription()
        let watch = WatchDay(prescription: d, plan: plan(), strengthDone: false, voiceLine: nil,
                             readiness: nil, units: .metric, now: day(1, hour: 7))
        XCTAssertEqual(watch.goalText(in: .metric), "29 min")
        XCTAssertTrue(watch.isMet(by: run(1, minutes: 19)))
        XCTAssertFalse(watch.isMet(by: run(1, minutes: 15)))

        let guide = RunGuide(day: watch)
        XCTAssertTrue(guide.isTimed)
        XCTAssertNil(guide.goalSeconds)
        XCTAssertEqual(guide.steps.count, 13)
        XCTAssertEqual(guide.position(atMeters: 9_999, seconds: 0), .timedStep(index: 0, remainingSeconds: 300))
        XCTAssertEqual(guide.position(atMeters: 0, seconds: 310), .timedStep(index: 1, remainingSeconds: 80))
        XCTAssertEqual(guide.position(atMeters: 0, seconds: 400), .timedStep(index: 2, remainingSeconds: 110))
        XCTAssertEqual(guide.position(atMeters: 0, seconds: 1_740), .complete)
        XCTAssertEqual(guide.steps[2].isWalk, true)
        XCTAssertEqual(guide.rep(at: 3)?.number, 2)
        XCTAssertEqual(guide.rep(at: 3)?.count, 6)
        XCTAssertEqual(guide.steps.compactMap(\.durationSeconds).reduce(0, +), 1_740)
    }

    func testTheNextSessionsGoToTheWorkoutApp() {
        let runs = WatchSchedulePlanner.runs(plan: plan(), today: day(0), prescription: nil, limit: 10)
        XCTAssertEqual(runs.map(\.day), [day(1), day(3), day(6)])
        XCTAssertEqual(runs.first?.displayName, "Run and walk · 26 min")
        XCTAssertTrue(runs.allSatisfy { $0.blocks.flattened.allSatisfy { $0.durationSeconds != nil } })
    }

    func testTheWeekReviewCallsNothingMissed() {
        let review = WeekReview(runs: [run(3, minutes: 26)], plan: plan(), today: day(6, hour: 12))
        XCTAssertEqual(review.plannedSessions, 3)
        XCTAssertEqual(review.completedSessions, 1)
        XCTAssertFalse(review.days.contains { $0.planMark == .missed })
        XCTAssertEqual(review.plannedKm, 0)
    }

    // MARK: - The stored plan

    func testThePlanSurvivesStorageAndIsNeverRepaced() throws {
        let plan = plan(.backToRunning, longest: 1_800)
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
        XCTAssertEqual(try decoder.decode(TrainingPlan.self, from: encoder.encode(plan)), plan)
        XCTAssertNil(TrainingPlanReconciler().retunedPlan(plan, toVDOT: 50, today: day(1)))
        XCTAssertEqual(TrainingPlanGenerator().withSessionNotes(plan), plan)
        XCTAssertNil(plan.buildShortfall)
        XCTAssertEqual(plan.displayName, "Back to running")
    }

    func testOtherPlansAreUntouched() {
        let fiveK = TrainingPlanGenerator().generate(TrainingPlanInputs(goal: .fiveK, tier: .easy, today: day(0)))
        XCTAssertNil(fiveK.runWalk)
        XCTAssertNil(fiveK.advancingRunWalk(runs: [], lastRunBeforeToday: nil, today: day(30)))
        XCTAssertFalse(fiveK.isRunWalkFinished)
        XCTAssertEqual(fiveK.currentWeekIndex(today: day(8)), 1)
    }

    func testForecastPlacesTheWholeSessionAndTheHeatLeavesItAlone() {
        let session = RunWalkPlanner.weeks[3]
        let run = RunForWeather(minutes: Double(session.totalSeconds) / 60)
        XCTAssertEqual(RunForWeather(Workout(session)), run)
        let today = DayPrescription.make(planStatus: PlanDayStatus(workout: Workout(session), isCompleted: false),
                                         readiness: nil, target: nil, easyPace: nil)
        XCTAssertEqual(today.flatMap { RunForWeather($0) }, run)
        XCTAssertNotNil(today?.runWalk)
        XCTAssertEqual(today?.eased(forFeelsLikeC: 30), today, "a session has no pace to slow")
    }
}
