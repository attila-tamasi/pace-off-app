// TrainingBreakTests.swift
// Covers what Pace Off does when the runner stops running: when it speaks
// up, that the voice line, the plan and the pushes follow, and that a run
// today ends it.

import XCTest
@testable import PaceOff

final class TrainingBreakTests: XCTestCase {

    private let cal = Calendar.current
    private let voice = VoiceCopy()

    /// 2026-06-10 is a Wednesday.
    private var now: Date { date(day: 10, hour: 7) }

    private func date(day: Int, hour: Int) -> Date {
        cal.date(from: DateComponents(year: 2026, month: 6, day: day, hour: hour))!
    }

    private func run(daysAgo: Int, km: Double = 5) -> RunRecord {
        let start = cal.date(byAdding: .day, value: -daysAgo, to: date(day: 10, hour: 6))!
        return RunRecord(startDate: start, endDate: start.addingTimeInterval(1_800),
                         distanceMeters: km * 1000, durationSeconds: 1_800)
    }

    private func target(runs: [RunRecord], lastRun: Date? = nil) -> RunTarget? {
        PushTargetEngine().target(.init(today: now, runs: runs, vo2Max: [], restingHeartRate: [], lastRunBeforeToday: lastRun))
    }

    private let longRun = PlanDayStatus(
        workout: Workout(kind: .long, distanceMeters: 14_000, paceMinSecPerKm: 340, paceMaxSecPerKm: 370), isCompleted: false)
    private let restDay = PlanDayStatus(
        workout: Workout(kind: .rest, distanceMeters: 0, paceMinSecPerKm: 0, paceMaxSecPerKm: 0), isCompleted: false)

    // MARK: - When it counts

    func test_startsAtAWeek_andNeedsAKnownRun() {
        XCTAssertNil(TrainingBreak(days: 6))
        XCTAssertEqual(TrainingBreak(days: 7)?.days, 7)
        XCTAssertNil(TrainingBreak(days: 999))
        XCTAssertNil(TrainingBreak(days: nil))
    }

    func test_daysOff_leavesTodaysRunOut_andFallsBackToTheOlderRun() {
        XCTAssertEqual(TrainingBreak.daysOff(runs: [run(daysAgo: 23), run(daysAgo: 0)], lastRunBeforeToday: nil, today: now), 23)
        let old = cal.date(byAdding: .day, value: -140, to: now)
        XCTAssertEqual(TrainingBreak.daysOff(runs: [], lastRunBeforeToday: old, today: now), 140)
        XCTAssertNil(TrainingBreak.daysOff(runs: [run(daysAgo: 0)], lastRunBeforeToday: nil, today: now))
    }

    func test_runnerBackAfterMonths_getsARestart_notTheFirstRunCard() throws {
        let old = cal.date(byAdding: .day, value: -140, to: now)
        let target = try XCTUnwrap(target(runs: [], lastRun: old))
        XCTAssertEqual(target.daysSinceLastRun, 140)
        XCTAssertEqual(target.tone, .restart)
        XCTAssertNil(self.target(runs: []))
    }

    // MARK: - Voice

    func test_voice_countsTheDays_andARunTodayEndsIt() throws {
        let state = VoiceState(target: try XCTUnwrap(target(runs: [run(daysAgo: 24)])), yesterday: nil, currentStreak: 0)
        XCTAssertEqual(voice.todayCard(for: state), "24 days without a run. Fitness is fading. 4 km easy today.")

        let ranToday = VoiceState(target: try XCTUnwrap(target(runs: [run(daysAgo: 24), run(daysAgo: 0, km: 3)])),
                                  yesterday: nil, currentStreak: 1)
        XCTAssertEqual(ranToday, .ranToday(streakDays: 1))
    }

    func test_everyLine_keepsToTheWordLimits() throws {
        for days in 21...23 {
            let trainingBreak = try XCTUnwrap(TrainingBreak(days: days))
            for state in [VoiceState.longBreak(trainingBreak, todayKm: 3), .longBreakPlanRest(trainingBreak)] {
                let notification = voice.notification(for: state), card = voice.todayCard(for: state)
                XCTAssertLessThanOrEqual(notification.split(separator: " ").count, 8, notification)
                XCTAssertLessThanOrEqual(card.split(separator: " ").count, 12, card)
            }
        }
    }

    func test_planRestDay_stillNamesTheBreak() throws {
        let target = try XCTUnwrap(target(runs: [run(daysAgo: 10)]))
        let day = DayPrescription.make(planStatus: restDay, readiness: .green, target: target, easyPace: nil, daysOff: 10)
        let state = VoiceState(target: target, yesterday: nil, currentStreak: 0, planStatus: restDay, prescription: day)
        XCTAssertEqual(state, .longBreakPlanRest(try XCTUnwrap(TrainingBreak(days: 10))))
    }

    // MARK: - Plan

    func test_planRun_isCutToTheRestart_afterTwoWeeks() throws {
        let runs = [run(daysAgo: 40)]
        let target = try XCTUnwrap(target(runs: runs))
        let day = try XCTUnwrap(DayPrescription.make(planStatus: longRun, readiness: .green, target: target,
                                                     easyPace: 360...390, daysOff: 40))
        XCTAssertEqual(day.adjustment, .easedAfterBreak)
        XCTAssertEqual(day.distanceMeters, target.distanceMeters)
        XCTAssertEqual(day.workoutKind, .easy)

        let shortBreak = DayPrescription.make(planStatus: longRun, readiness: .green, target: target, easyPace: nil, daysOff: 13)
        XCTAssertNil(shortBreak?.adjustment)
        XCTAssertEqual(shortBreak?.distanceMeters, 14_000)
    }

    // MARK: - Pushes

    private func pushes(gap: Int, unwell: Bool = false) -> [DailyPush] {
        let day = unwell ? DayPrescription.make(planStatus: longRun, readiness: .red, target: nil, easyPace: nil, unwell: true) : nil
        return DailyPushPlanner().pushes(for: .init(now: now, body: "Run.", runs: [], plan: nil, planStatus: nil,
                                                    prescription: day, daysSinceLastRun: gap))
    }

    func test_awayNudges_areScheduledFromTheLastRun() throws {
        let away = pushes(gap: 0).filter { $0.slot.awayDays != nil }
        XCTAssertEqual(away.map(\.slot), [.awayWeek, .awayTwoWeeks, .awayThreeWeeks, .awayMonth, .awayTwoMonths])
        XCTAssertEqual(away.first?.fireDate, date(day: 17, hour: 8))
    }

    func test_awayNudges_skipTheOnesPastAndTomorrow() {
        // Day 13: tomorrow's own morning push covers day 14.
        XCTAssertEqual(pushes(gap: 13).filter { $0.slot.awayDays != nil }.map(\.slot),
                       [.awayThreeWeeks, .awayMonth, .awayTwoMonths])
        XCTAssertTrue(pushes(gap: 80).allSatisfy { $0.slot.awayDays == nil })
        XCTAssertTrue(pushes(gap: 999).allSatisfy { $0.slot.awayDays == nil })
        XCTAssertTrue(pushes(gap: 13, unwell: true).allSatisfy { $0.slot.awayDays == nil })
    }

    func test_nextMorning_countsTheDay() {
        XCTAssertEqual(pushes(gap: 22).first { $0.slot == .nextMorning }?.body,
                       "23 days without a run. One easy run ends it. Open Pace Off for today's.")
        XCTAssertEqual(pushes(gap: 2).first { $0.slot == .nextMorning }?.body, DailyPushPlanner.newDayBody)
    }
}
