// MinimumDayTests.swift
// "Not feeling it today": ten easy minutes in place of the day's run, on
// every surface that shows the day, and counted as done.

import XCTest

final class MinimumDayTests: XCTestCase {

    private let cal = Calendar.current
    private let easyBand: ClosedRange<Double> = 330...350
    private let kettlebell = StrengthSession(equipment: .kettlebell, minutes: 35, notes: "Swings")
    private let threshold = Workout(kind: .threshold, distanceMeters: 10_000, paceMinSecPerKm: 280, paceMaxSecPerKm: 295)

    private func date(day: Int = 6, hour: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 1, day: day, hour: hour))!
    }

    private func run(day: Int = 6, minutes: Double, km: Double) -> RunRecord {
        let start = date(day: day, hour: 7)
        return RunRecord(startDate: start, endDate: start.addingTimeInterval(minutes * 60),
                         distanceMeters: km * 1000, durationSeconds: minutes * 60)
    }

    private func target(km: Double, daysSinceLastRun: Int = 1) -> RunTarget {
        RunTarget(distanceMeters: km * 1000, tone: .firm, daysSinceLastRun: daysSinceLastRun,
                  vo2MaxSlope: nil, baselineMeters: km * 1000, ceilingClamped: false,
                  fatigueGuardActive: false, capMeters: km * 1400, computedAt: date(hour: 7))
    }

    private func status(_ workout: Workout, strength: StrengthSession? = nil) -> PlanDayStatus {
        PlanDayStatus(workout: workout, isCompleted: false, strength: strength)
    }

    private func day(_ workout: Workout?, strength: StrengthSession? = nil, readiness: ReadinessLevel? = .green,
                     km: Double = 6, chosen: Bool = true, unwell: Bool = false,
                     ran: RunRecord? = nil) throws -> DayPrescription {
        try XCTUnwrap(DayPrescription.make(
            planStatus: workout.map { status($0, strength: strength) }, readiness: readiness,
            target: target(km: km), easyPace: workout == nil ? nil : easyBand,
            longestRunTodayMeters: ran?.distanceMeters ?? 0, unwell: unwell,
            minimumChosen: chosen, longestRunTodaySeconds: ran?.durationSeconds ?? 0))
    }

    // MARK: - The day

    func testAPlanRunBecomesTenEasyMinutes() throws {
        let d = try day(threshold, strength: kettlebell)
        XCTAssertEqual(d.kind, .run)
        XCTAssertEqual(d.source, .plan)
        XCTAssertEqual(d.workoutKind, .easy)
        XCTAssertEqual(d.minutes, 10)
        XCTAssertEqual(d.adjustment, .minimumByChoice)
        XCTAssertEqual(d.summary, "10 min easy")
        XCTAssertNil(d.distanceText)
        XCTAssertNil(d.runWorkout)
        XCTAssertNil(d.strength)
        XCTAssertEqual(d.planWorkout, threshold)
        XCTAssertFalse(d.canBeMinimum)
    }

    func testTheDailyTargetBecomesTenEasyMinutes() throws {
        let d = try day(nil)
        XCTAssertEqual(d.source, .dailyTarget)
        XCTAssertEqual(d.minutes, 10)
        XCTAssertNil(d.capNote)
    }

    func testTenMinutesIsDoneWhateverTheDistance() throws {
        XCTAssertTrue(try day(threshold, ran: run(minutes: 10, km: 1.2)).isDone)
        XCTAssertTrue(try day(nil, ran: run(minutes: 9.6, km: 1.2)).isDone)
        XCTAssertFalse(try day(threshold, ran: run(minutes: 8, km: 2)).isDone)
        XCTAssertFalse(try day(threshold, chosen: false, ran: run(minutes: 10, km: 1.2)).isDone)
    }

    func testRestUnwellAndTheRaceStayAsTheyAre() throws {
        let race = Workout(kind: .race, distanceMeters: 21_100, paceMinSecPerKm: 0, paceMaxSecPerKm: 0)
        XCTAssertEqual(try day(.rest).kind, .rest)
        XCTAssertEqual(try day(.rest, strength: kettlebell).kind, .strength)
        XCTAssertEqual(try day(race).kind, .race)
        XCTAssertNil(try day(race).minutes)
        XCTAssertEqual(try day(threshold, unwell: true).adjustment, .restForUnwell)
    }

    // MARK: - When it's offered

    func testItsOfferedOnlyWithALongerRunAhead() throws {
        XCTAssertTrue(try day(threshold, chosen: false).canBeMinimum)
        XCTAssertTrue(try day(nil, readiness: .yellow, chosen: false).canBeMinimum)
        XCTAssertTrue(try day(nil, readiness: nil, chosen: false).canBeMinimum)
        XCTAssertFalse(try day(threshold, readiness: .red, chosen: false).canBeMinimum)
        XCTAssertFalse(try day(threshold, chosen: false, unwell: true).canBeMinimum)
        XCTAssertFalse(try day(.rest, chosen: false).canBeMinimum)
        XCTAssertFalse(try day(nil, km: 1, chosen: false).canBeMinimum)
        XCTAssertFalse(try day(threshold, chosen: false, ran: run(minutes: 20, km: 4)).canBeMinimum)
    }

    // MARK: - The choice

    func testTheChoiceIsTodaysOnlyAndCanBeTakenBack() {
        let defaults = UserDefaults(suiteName: "MinimumDayTests")!
        defaults.removePersistentDomain(forName: "MinimumDayTests")
        XCTAssertFalse(MinimumDay.isChosen(in: defaults, now: date(hour: 9)))
        MinimumDay.save(true, in: defaults, now: date(hour: 9))
        XCTAssertTrue(MinimumDay.isChosen(in: defaults, now: date(hour: 20)))
        XCTAssertFalse(MinimumDay.isChosen(in: defaults, now: date(day: 7, hour: 9)))
        MinimumDay.save(false, in: defaults, now: date(hour: 10))
        XCTAssertFalse(MinimumDay.isChosen(in: defaults, now: date(hour: 10)))
        defaults.removePersistentDomain(forName: "MinimumDayTests")
    }

    // MARK: - What each surface says

    func testTheVoiceLineAsksForTenMinutesAndThenSaysItCounts() throws {
        func state(_ d: DayPrescription, gap: Int) -> VoiceState {
            VoiceState(target: target(km: 6, daysSinceLastRun: gap), yesterday: nil, currentStreak: 1, prescription: d)
        }
        XCTAssertEqual(state(try day(threshold), gap: 23), .minimumDay)
        XCTAssertEqual(state(try day(nil, ran: run(minutes: 4, km: 0.6)), gap: 0), .minimumDay)
        XCTAssertEqual(state(try day(nil, ran: run(minutes: 11, km: 1.6)), gap: 0), .minimumDone)
        XCTAssertEqual(VoiceCopy().notification(for: .minimumDay), "10 easy minutes. Just get out the door.")
    }

    private func pushes(_ d: DayPrescription, runs: [RunRecord] = [], strength: StrengthSession? = nil) -> [DailyPush] {
        DailyPushPlanner(calendar: cal).pushes(for: DailyPushPlanner.Inputs(
            now: date(hour: 7), body: "10 easy minutes. Just get out the door.", runs: runs, plan: nil,
            planStatus: status(threshold, strength: strength), prescription: d))
    }

    func testOnlyTheAfternoonPushOffersIt() throws {
        let offered = pushes(try day(threshold, chosen: false))
        XCTAssertEqual(offered.filter(\.offersMinimum).map(\.slot), [.afternoon])
        XCTAssertFalse(pushes(try day(threshold, readiness: .red, chosen: false)).contains(where: \.offersMinimum))
    }

    func testThePushesFollowTheChoice() throws {
        let chosen = pushes(try day(threshold, strength: kettlebell), strength: kettlebell)
        XCTAssertEqual(chosen.first { $0.slot == .afternoon }?.body, "Reminder: 10 easy minutes. Just get out the door.")
        XCTAssertFalse(chosen.contains(where: \.offersMinimum))
        let short = run(minutes: 10, km: 1.5)
        let done = pushes(try day(threshold, strength: kettlebell, ran: short), runs: [short], strength: kettlebell)
        XCTAssertFalse(done.contains { [.morning, .afternoon, .evening].contains($0.slot) })
    }

    func testTheWidgetAndSiriSayTenMinutes() throws {
        for workout in [threshold, nil] {
            let cache = WidgetCache(target: target(km: 6), voiceLine: "x", runCompletedToday: false,
                                    planStatus: workout.map { status($0, strength: kettlebell) },
                                    prescription: try day(workout, strength: kettlebell))
            let defaults = UserDefaults(suiteName: "MinimumDayWidget")!
            defaults.removePersistentDomain(forName: "MinimumDayWidget")
            XCTAssertTrue(cache.save(to: defaults, now: date(hour: 8)))
            let read = WidgetCache.load(from: defaults)
            XCTAssertEqual(read, cache)
            XCTAssertEqual(read.goal(in: .metric)?.number, "10")
            XCTAssertEqual(read.goal(in: .metric)?.unit, "min")
            XCTAssertNil(read.distanceText)
            XCTAssertNil(read.strengthSummary)
            XCTAssertEqual(SiriAnswer.runToday(read, now: date(hour: 8)),
                           workout == nil ? "Today's run: 10 min." : "Today's run: 10 min easy.")
            defaults.removePersistentDomain(forName: "MinimumDayWidget")
        }
    }

    func testOurWatchAppRunsItByTime() throws {
        let watchDay = WatchDay(prescription: try day(threshold), plan: nil, strengthDone: false, voiceLine: nil,
                                readiness: nil, units: .metric, now: date(hour: 7))
        guard case .day(let sent)? = WatchDay.message(from: WatchDay.context(for: .day(watchDay))) else {
            return XCTFail("the day didn't arrive")
        }
        XCTAssertEqual(sent.goalText(in: .metric), "10 min")
        XCTAssertNil(sent.paceText(in: .metric))
        XCTAssertTrue(sent.isDone(lastWatchRun: run(minutes: 10, km: 1.1)))
        XCTAssertFalse(sent.isDone(lastWatchRun: run(minutes: 7, km: 3)))

        let guide = RunGuide(day: sent)
        XCTAssertEqual(guide.position(atMeters: 5_000, seconds: 60), .timed(remainingSeconds: 540))
        XCTAssertEqual(guide.position(atMeters: 100, seconds: 600), .complete)
    }

    func testAppleWorkoutGetsATimedRun() throws {
        let plan = TrainingPlanGenerator().generate(TrainingPlanInputs(goal: .tenK, tier: .medium, vo2Max: 48))
        let today = try XCTUnwrap((0..<7).map { plan.firstDay.addingTimeInterval(Double($0) * 86_400 + 12 * 3600) }
            .first { plan.todayWorkout(today: $0).map { $0.kind != .rest && $0.kind != .race } ?? false })
        let first = try XCTUnwrap(WatchSchedulePlanner.runs(plan: plan, today: today, prescription: try day(threshold),
                                                            limit: 20).first)
        XCTAssertEqual(first.displayName, "Easy · 10 min")
        XCTAssertEqual(first.blocks.flattened.map(\.durationSeconds), [600])
    }

    // MARK: - Looking back

    func testTheLedgerRemembersTheChoice() throws {
        let file = RunLedgerFile().recording(prescription: try day(threshold), readiness: .green, runs: [],
                                             now: date(hour: 9), calendar: cal)
        XCTAssertEqual(file.minimumDays, [cal.startOfDay(for: date(hour: 9))])
        XCTAssertEqual(file.days.first?.prescription?.durationSeconds, 600)
        let undone = file.recording(prescription: try day(threshold, chosen: false), readiness: .green, runs: [],
                                    now: date(hour: 10), calendar: cal)
        XCTAssertTrue(undone.minimumDays.isEmpty)
    }

    func testShortDaysAreCountedOverSevenDays() {
        let days = Set([31, 32, 35, 37].map { cal.startOfDay(for: date(day: $0, hour: 9)) })
        XCTAssertEqual(MinimumDay.countInLastWeek(days, today: date(day: 37, hour: 9)), 4)
        XCTAssertEqual(MinimumDay.countInLastWeek(days, today: date(day: 38, hour: 9)), 3)
    }

    func testAShortDayIsDoneInTheWeek() throws {
        let plan = TrainingPlanGenerator().generate(TrainingPlanInputs(goal: .tenK, tier: .medium, vo2Max: 48,
                                                                      today: date(day: 5, hour: 9)))
        let made = TrainingPlan(id: plan.id, goal: plan.goal, tier: plan.tier, longRunDay: plan.longRunDay,
                                weeks: plan.weeks, vdot: plan.vdot, usedBeginnerDefault: false,
                                createdAt: date(day: 5, hour: 9), startDate: plan.startDate)
        let runDay = try XCTUnwrap((5...11).first {
            made.todayWorkout(today: date(day: $0, hour: 12)).map { $0.kind != .rest && $0.distanceMeters > 3_000 } ?? false
        })
        let start = cal.startOfDay(for: date(day: runDay, hour: 12))
        func mark(_ minutes: Double, _ days: Set<Date>) -> WeekReview.PlanMark? {
            WeekReview(runs: [run(day: runDay, minutes: minutes, km: 1.5)], plan: made, minimumDays: days,
                       today: date(day: runDay + 1, hour: 9)).days.first { $0.date == start }?.planMark
        }
        XCTAssertEqual(mark(10, [start]), .done)
        XCTAssertEqual(mark(10, []), .missed)
        XCTAssertEqual(mark(5, [start]), .missed)
    }
}
