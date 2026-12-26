import XCTest

final class DayReasoningTests: XCTestCase {

    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 7))!
    private let threshold = Workout(kind: .threshold, distanceMeters: 10_000, paceMinSecPerKm: 280, paceMaxSecPerKm: 295)
    private let easy = Workout(kind: .easy, distanceMeters: 8_000, paceMinSecPerKm: 325, paceMaxSecPerKm: 345)

    private func readiness(_ level: ReadinessLevel, hrv: Double = 62, bpm: Double = 51,
                           feeling: CheckInFeeling? = nil) -> DailyReadiness {
        DailyReadiness(level: level, sentence: "", hrvMs: hrv, hrvBaselineMs: 63, restingHR: bpm, restingHRBaseline: 51,
                       feeling: feeling)
    }

    private func target(km: Double = 8, usual: Double = 7.2, tone: Tone = .firm, days: Int = 1, slope: Double? = nil,
                        guardOn: Bool = false, readinessCap: Bool = false) -> RunTarget {
        RunTarget(distanceMeters: km * 1000, tone: tone, daysSinceLastRun: days, vo2MaxSlope: slope,
                  baselineMeters: usual * 1000, ceilingClamped: false, fatigueGuardActive: guardOn,
                  readinessCapApplied: readinessCap, capMeters: 12_000)
    }

    private func reasons(_ workout: Workout?, _ ready: DailyReadiness?, target: RunTarget? = nil, cap: Double? = nil,
                         yesterday: Double = 0, daysOff: Int? = 1, minimum: Bool = false, heatC: Double? = nil) -> [DayReason] {
        let day = DayPrescription.make(
            planStatus: workout.map { PlanDayStatus(workout: $0, isCompleted: false) }, readiness: ready?.level,
            target: target, easyPace: 325...345, singleRunCapMeters: cap, unwell: ready?.feeling == .unwell,
            daysOff: daysOff, minimumChosen: minimum)!.eased(forFeelsLikeC: heatC)
        return DayReasoning.reasons(for: day, readiness: ready, target: target, plan: nil, yesterdayMeters: yesterday,
                                    daysOff: daysOff, now: now, units: .metric)
    }

    func testReadinessNamesTheFurthestSignalFirst() {
        let found = reasons(threshold, readiness(.red, hrv: 44, bpm: 56))
        XCTAssertEqual(found.first?.text,
                       "HRV 44 ms, usually 63 · Resting heart rate 56 bpm, usually 51, so today is cut short and easy.")
        XCTAssertEqual(found.first?.pushText, "HRV is low, so today is cut short and easy.")
    }

    func testAYellowDayThatChangedNothingIsNoReason() {
        XCTAssertEqual(reasons(threshold, readiness(.yellow, hrv: 55)).first?.text,
                       "HRV 55 ms, usually 63, so today's threshold runs easy.")
        XCTAssertEqual(reasons(easy, readiness(.yellow, hrv: 55)).map(\.kind), [.source])
    }

    func testThePlansRunOnAnOrdinaryDay() {
        let found = reasons(easy, readiness(.green))
        XCTAssertEqual(found.map(\.kind), [.source, .recovered])
        XCTAssertEqual(found.first?.text, "Your plan has easy, 8.0 km · 5:25–5:45/km.")
        XCTAssertNil(DayReasoning.pushLead(found))
    }

    func testCapAndHeatFollowReadiness() {
        let found = reasons(Workout(kind: .long, distanceMeters: 20_000, paceMinSecPerKm: 325, paceMaxSecPerKm: 345),
                            readiness(.red, hrv: 44), cap: 11_000, heatC: 30)
        XCTAssertEqual(found.map(\.kind), [.readiness, .cap, .heat, .source])
    }

    func testTheRunnersOwnWordStandsAlone() {
        XCTAssertEqual(reasons(easy, readiness(.red, feeling: .unwell)).first?.kind, .unwell)
        XCTAssertEqual(reasons(easy, readiness(.green), minimum: true).map(\.kind), [.minimum, .source])
    }

    func testTheDailyTargetsReasons() {
        XCTAssertEqual(reasons(nil, readiness(.green), target: target(days: 2)).map(\.kind), [.push, .source])
        XCTAssertTrue(reasons(nil, nil, target: target(slope: -0.2))[0].text.contains("VO₂ max is falling"))
        XCTAssertEqual(reasons(nil, readiness(.green), target: target(km: 4.3, tone: .recovery), yesterday: 15_000)[0].text,
                       "Yesterday was long at 15 km, so today is short.")
        XCTAssertEqual(reasons(nil, nil, target: target(km: 7.2, guardOn: true)).map(\.kind), [.restingHR, .source])
        XCTAssertEqual(reasons(nil, nil, target: target(km: 7.2)).map(\.kind), [.source])
    }

    func testABreakSaysHowLong() {
        XCTAssertEqual(reasons(nil, nil, target: target(km: 3, tone: .restart, days: 23), daysOff: 23).map(\.text),
                       ["23 days without a run, so today restarts short and easy."])
        XCTAssertEqual(reasons(nil, nil, target: target(km: 3, tone: .restart, days: 4), daysOff: 4).map(\.text),
                       ["4 days since your last run, so today restarts easy."])
    }

    // MARK: - The day before its runs

    func testTheDayWithoutTodaysRuns() throws {
        func run(_ daysAgo: Double, km: Double) -> RunRecord {
            let start = now.addingTimeInterval(-daysAgo * 86_400)
            return RunRecord(startDate: start, endDate: start.addingTimeInterval(km * 330), distanceMeters: km * 1000,
                             durationSeconds: km * 330)
        }
        let before = [run(6, km: 8), run(4, km: 8), run(1, km: 8)]
        func day(_ runs: [RunRecord]) -> DayPrescription? {
            DayPrescription.beforeTodaysRuns(snapshot: HealthDataSnapshot(runs: runs), planStatus: nil, plan: nil,
                                             readiness: nil, heat: nil, minimumChosen: false, hasRunBefore: true,
                                             units: .metric, now: now)
        }
        let shown = try XCTUnwrap(day(before))
        XCTAssertEqual(day(before + [run(0, km: 3), run(0, km: 2)]), shown)
    }

    // MARK: - The morning push

    private func pushes(_ workout: Workout, _ ready: DailyReadiness) -> [DailyPush] {
        let status = PlanDayStatus(workout: workout, isCompleted: false)
        let day = DayPrescription.make(planStatus: status, readiness: ready.level, target: nil, easyPace: 325...345)!
        let lead = DayReasoning.pushLead(DayReasoning.reasons(for: day, readiness: ready, target: nil, plan: nil,
                                                              now: now, units: .metric))
        return DailyPushPlanner().pushes(for: DailyPushPlanner.Inputs(
            now: now, body: "Go.", runs: [], plan: nil, planStatus: status, prescription: day, leadReason: lead))
    }

    func testTheMorningPushLeadsWithTheReason() {
        let changed = pushes(threshold, readiness(.yellow, hrv: 55))
        XCTAssertEqual(changed.first { $0.slot == .morning }?.body,
                       "HRV is low, so today's threshold runs easy. Today's plan: 10.0 km · 5:25–5:45/km.")
        XCTAssertEqual(changed.first { $0.slot == .afternoon }?.body,
                       "Reminder: Today's plan: 10.0 km · 5:25–5:45/km. Readiness is yellow, so today's threshold runs easy.")
        XCTAssertEqual(pushes(easy, readiness(.green)).first { $0.slot == .morning }?.body,
                       "Today's plan: 8.0 km · 5:25–5:45/km.")
    }
}
