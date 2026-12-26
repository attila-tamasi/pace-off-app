import XCTest

final class RunReviewTests: XCTestCase {

    private let cal = Calendar.current
    private let today = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 18))!

    private func run(km: Double, pace: Double, id: UUID = UUID(), at start: Date? = nil) -> RunRecord {
        let start = start ?? today
        return RunRecord(id: id, startDate: start, endDate: start.addingTimeInterval(km * pace),
                         distanceMeters: km * 1000, durationSeconds: km * pace)
    }

    private func workout(_ kind: WorkoutKind, km: Double, band: ClosedRange<Double> = 325...345) -> Workout {
        Workout(kind: kind, distanceMeters: km * 1000, paceMinSecPerKm: band.lowerBound, paceMaxSecPerKm: band.upperBound)
    }

    private func planDay(_ workout: Workout, readiness: ReadinessLevel? = .green, cap: Double? = nil, unwell: Bool = false,
                         minimum: Bool = false, strength: StrengthSession? = nil) -> LedgerPrescription {
        let day = DayPrescription.make(
            planStatus: PlanDayStatus(workout: workout, isCompleted: false, strength: strength),
            readiness: readiness, target: nil, easyPace: 325...345, singleRunCapMeters: cap, unwell: unwell,
            minimumChosen: minimum)!
        return LedgerPrescription(day, readiness: readiness)
    }

    private func targetDay(km: Double, readiness: ReadinessLevel? = nil) -> LedgerPrescription {
        LedgerPrescription(targetPrescription(km: km), readiness: readiness)
    }

    private func targetPrescription(km: Double) -> DayPrescription {
        let target = RunTarget(distanceMeters: km * 1000, tone: .firm, daysSinceLastRun: 1, vo2MaxSlope: nil,
                               baselineMeters: km * 1000, ceilingClamped: false, fatigueGuardActive: false,
                               capMeters: km * 1400)
        return DayPrescription.make(planStatus: nil, readiness: nil, target: target, easyPace: nil)!
    }

    private func verdict(_ run: RunRecord, _ asked: LedgerPrescription, main: Bool = true, fastestKm: Double? = nil,
                         hard: Double? = nil) -> RunVerdict {
        RunReviewFacts(run: run, asked: asked, isMainRun: main, fastestKmSeconds: fastestKm, shareAboveZone2: hard).verdict
    }

    // MARK: - Verdicts

    func testAnEasyRunInsideItsBandIsOnPlan() {
        XCTAssertEqual(verdict(run(km: 8, pace: 335), planDay(workout(.easy, km: 8))), .onPlan)
    }

    func testDoneMeansWhatTodaySays() {
        let easy = planDay(workout(.easy, km: 10))
        XCTAssertEqual(verdict(run(km: 8.5, pace: 335), easy), .onPlan)
        XCTAssertEqual(verdict(run(km: 8.4, pace: 335), easy), .cutShort)
        XCTAssertEqual(verdict(run(km: 9.4, pace: 335), targetDay(km: 10)), .cutShort)
        XCTAssertEqual(verdict(run(km: 9.5, pace: 335), targetDay(km: 10)), .onPlan)
    }

    func testAnEasyRunFasterThanItsBandIsTooFast() {
        let easy = planDay(workout(.easy, km: 8))
        XCTAssertEqual(verdict(run(km: 8, pace: 300), easy), .tooFast)
        XCTAssertEqual(verdict(run(km: 8, pace: 320), easy), .onPlan, "within GPS error")
        XCTAssertEqual(verdict(run(km: 8, pace: 300), planDay(workout(.long, km: 8))), .tooFast)
    }

    func testAnEasyRunIsOnlyTooSlowWellBelowItsBand() {
        let easy = planDay(workout(.easy, km: 8))
        XCTAssertEqual(verdict(run(km: 8, pace: 365), easy), .onPlan)
        XCTAssertEqual(verdict(run(km: 8, pace: 400), easy), .tooSlow)
    }

    func testAnEasyRunTooHardByHeartRate() {
        let easy = planDay(workout(.easy, km: 8))
        XCTAssertEqual(verdict(run(km: 8, pace: 335), easy, hard: 0.35), .easyTooHard)
        XCTAssertEqual(verdict(run(km: 8, pace: 335), easy, hard: 0.20), .onPlan)
        XCTAssertEqual(verdict(run(km: 8, pace: 335), planDay(workout(.threshold, km: 8, band: 280...295)), hard: 0.6), .onPlan)
        XCTAssertEqual(verdict(run(km: 8, pace: 335), targetDay(km: 8, readiness: .yellow), hard: 0.35), .easyTooHard)
    }

    func testLongerThanAsked() {
        let easy = planDay(workout(.easy, km: 8))
        XCTAssertEqual(verdict(run(km: 9.9, pace: 335), easy), .wentLong)
        XCTAssertEqual(verdict(run(km: 9.5, pace: 335), easy), .onPlan)
        XCTAssertEqual(verdict(run(km: 3.9, pace: 335), planDay(workout(.easy, km: 3))), .onPlan, "under a km more")
    }

    func testPastTheCapBeatsEveryOtherVerdict() {
        let capped = planDay(workout(.long, km: 16), cap: 11_000)
        XCTAssertNotNil(capped.cappedAtMeters)
        XCTAssertEqual(verdict(run(km: 16, pace: 290), capped, hard: 0.5), .wentLong)
    }

    func testASessionsAverageIsNotHeldAgainstItsBand() {
        let tempo = planDay(workout(.threshold, km: 10, band: 280...295))
        XCTAssertEqual(verdict(run(km: 10, pace: 330), tempo), .onPlan)
        XCTAssertEqual(verdict(run(km: 10, pace: 330), tempo, fastestKm: 288), .onPlan)
        XCTAssertEqual(verdict(run(km: 10, pace: 330), tempo, fastestKm: 320), .tooSlow)
        XCTAssertEqual(verdict(run(km: 10, pace: 330), planDay(workout(.interval, km: 10, band: 260...270)), fastestKm: 320),
                       .onPlan, "intervals can be shorter than a km")
    }

    func testAHardSessionWithoutItsPaceIsOnlyCalledDone() {
        let tempo = planDay(workout(.threshold, km: 10, band: 280...295))
        func headline(fastestKm: Double?) -> String {
            CoachTemplates.note(for: RunReviewFacts(run: run(km: 10, pace: 330), asked: tempo, fastestKmSeconds: fastestKm),
                                units: UnitFormatter(unit: .kilometers)).headline
        }
        XCTAssertEqual(headline(fastestKm: nil), "Session done")
        XCTAssertEqual(headline(fastestKm: 288), "On plan")
    }

    func testARunNobodyAskedFor() {
        XCTAssertEqual(verdict(run(km: 5, pace: 335), planDay(.rest)), .unplanned)
        XCTAssertEqual(verdict(run(km: 5, pace: 335), planDay(workout(.easy, km: 8), unwell: true)), .unplanned)
        XCTAssertEqual(verdict(run(km: 2, pace: 335), planDay(workout(.easy, km: 8)), main: false), .unplanned)
    }

    func testTheTenMinutesAreJudgedByTime() {
        let day = planDay(workout(.easy, km: 8), minimum: true)
        XCTAssertEqual(verdict(run(km: 1.4, pace: 430), day), .onPlan)
        XCTAssertEqual(verdict(run(km: 1.0, pace: 430), day), .cutShort)
        XCTAssertEqual(verdict(run(km: 5, pace: 300), day, hard: 0.9), .onPlan)
    }

    func testARunWalkSessionIsDoneWithoutItsWarmUp() {
        let session = RunWalkSession(runs: 6, runSeconds: 90, walkSeconds: 120)
        let day = planDay(Workout(session))
        XCTAssertEqual(day.doneSeconds, session.doneSeconds)
        XCTAssertEqual(verdict(run(km: 2, pace: session.doneSeconds / 2 + 1), day), .onPlan)
        XCTAssertEqual(verdict(run(km: 2, pace: session.doneSeconds / 2 - 1), day), .cutShort)
    }

    func testARaceIsJudgedByItsFinish() {
        let race = planDay(workout(.race, km: 21.1), readiness: .red)
        XCTAssertEqual(verdict(run(km: 21.3, pace: 260), race, hard: 0.99), .onPlan)
        XCTAssertEqual(verdict(run(km: 12, pace: 260), race), .cutShort)
    }

    // MARK: - The words

    /// A day and a run for every verdict and every branch of its text.
    private var everyCase: [RunReviewFacts] {
        let easy = planDay(workout(.easy, km: 8)), long = planDay(workout(.long, km: 16))
        let tempo = planDay(workout(.threshold, km: 10, band: 280...295))
        let strength = StrengthSession(equipment: .kettlebell, minutes: 35, notes: "")
        let race = planDay(workout(.race, km: 21.1)), minimum = planDay(workout(.easy, km: 8), minimum: true)
        let session = planDay(Workout(RunWalkSession(runs: 6, runSeconds: 90, walkSeconds: 120)))
        return [
            RunReviewFacts(run: run(km: 8.1, pace: 335), asked: easy),
            RunReviewFacts(run: run(km: 8.1, pace: 335), asked: easy, fadeSecondsPerKm: 24),
            RunReviewFacts(run: run(km: 8.1, pace: 320), asked: easy),
            RunReviewFacts(run: run(km: 8.1, pace: 360), asked: easy),
            RunReviewFacts(run: run(km: 16, pace: 335), asked: long),
            RunReviewFacts(run: run(km: 10, pace: 330), asked: tempo),
            RunReviewFacts(run: run(km: 10, pace: 330), asked: tempo, fastestKmSeconds: 288),
            RunReviewFacts(run: run(km: 6, pace: 330), asked: targetDay(km: 6)),
            RunReviewFacts(run: run(km: 21.2, pace: 290), asked: race),
            RunReviewFacts(run: run(km: 1.5, pace: 430), asked: minimum),
            RunReviewFacts(run: run(km: 4, pace: 430), asked: session),
            RunReviewFacts(run: run(km: 8, pace: 290), asked: easy, fadeSecondsPerKm: 20),
            RunReviewFacts(run: run(km: 16, pace: 290), asked: long),
            RunReviewFacts(run: run(km: 8, pace: 420), asked: easy),
            RunReviewFacts(run: run(km: 10, pace: 330), asked: tempo, fastestKmSeconds: 320),
            RunReviewFacts(run: run(km: 5, pace: 330), asked: easy),
            RunReviewFacts(run: run(km: 1, pace: 330), asked: minimum),
            RunReviewFacts(run: run(km: 15, pace: 330), asked: race),
            RunReviewFacts(run: run(km: 12, pace: 335), asked: easy),
            RunReviewFacts(run: run(km: 15, pace: 335), asked: planDay(workout(.long, km: 16), cap: 11_000)),
            RunReviewFacts(run: run(km: 8, pace: 335), asked: easy, shareAboveZone2: 0.35),
            RunReviewFacts(run: run(km: 5, pace: 335), asked: planDay(.rest)),
            RunReviewFacts(run: run(km: 5, pace: 335), asked: planDay(.rest, strength: strength)),
            RunReviewFacts(run: run(km: 5, pace: 335), asked: planDay(workout(.easy, km: 8), unwell: true)),
            RunReviewFacts(run: run(km: 2, pace: 335), asked: easy, isMainRun: false),
        ]
    }

    func testEveryVerdictHasAText() {
        XCTAssertEqual(Set(everyCase.map(\.verdict)), Set(RunVerdict.allCases))
        for units in [UnitFormatter.metric, UnitFormatter(unit: .miles, locale: Locale(identifier: "en_US"))] {
            let notes = everyCase.map { CoachTemplates.note(for: $0, units: units) }
            XCTAssertEqual(Set(notes.map(\.body)).count, notes.count, "each case reads differently")
            for note in notes {
                XCTAssertFalse(note.headline.isEmpty)
                XCTAssertFalse(note.tip.isEmpty)
                XCTAssertFalse("\(note.headline) \(note.body) \(note.tip)".contains("\u{2014}"))
                XCTAssertLessThanOrEqual(note.body.count, 260, note.body)
            }
        }
    }

    /// A template with "one" or "half" in it would turn good rewordings
    /// away, and one that fails its own check could never be reworded.
    func testTheTemplatesPassTheirOwnCheck() {
        for facts in everyCase {
            let note = CoachTemplates.note(for: facts, units: .metric)
            XCTAssertEqual(NarrationCheck.numberWords(in: "\(note.body) \(note.tip)"), [], note.body)
            XCTAssertTrue(NarrationCheck.accepts(body: note.body, tip: note.tip, for: note), note.body)
        }
    }

    func testTheNumbersInTheText() {
        let easy = planDay(workout(.easy, km: 8))
        let fast = CoachTemplates.note(for: RunReviewFacts(run: run(km: 8, pace: 300), asked: easy), units: .metric)
        XCTAssertEqual(fast.headline, "Too fast")
        XCTAssertTrue(fast.body.hasPrefix("5:00/km on an easy run set at 5:25–5:45/km."), fast.body)
        let short = CoachTemplates.note(for: RunReviewFacts(run: run(km: 5, pace: 335), asked: easy), units: .metric)
        XCTAssertTrue(short.body.hasPrefix("5 km of the 8 km asked."), short.body)
        let hard = CoachTemplates.note(for: RunReviewFacts(run: run(km: 8, pace: 335), asked: easy, shareAboveZone2: 0.35), units: .metric)
        XCTAssertTrue(hard.body.hasPrefix("35% of this run was above zone 2"), hard.body)
    }

    // MARK: - A model's wording

    private var tooFast: CoachNote {
        CoachTemplates.note(for: RunReviewFacts(run: run(km: 8, pace: 300), asked: planDay(workout(.easy, km: 8))), units: .metric)
    }

    private let goodTip = "Hold back early next time, and let the watch keep you honest."

    func testAFaithfulRewordingIsAccepted() {
        XCTAssertTrue(NarrationCheck.accepts(
            body: "You ran 5:00/km when the easy band was 5:25–5:45/km. Easy only helps if it stays easy.",
            tip: goodTip, for: tooFast))
    }

    func testSwappedNumbersAreRejected() {
        XCTAssertFalse(NarrationCheck.accepts(
            body: "The band was 5:25–5:45/km and you ran 5:00/km. Easy only helps if it stays easy.",
            tip: goodTip, for: tooFast))
    }

    func testChangedUnitsAreRejected() {
        XCTAssertFalse(NarrationCheck.accepts(
            body: "You ran 5:00/mi when the easy band was 5:25–5:45/mi. Easy only helps if it stays easy.",
            tip: goodTip, for: tooFast))
    }

    func testAnotherVerdictIsRejected() {
        XCTAssertFalse(NarrationCheck.accepts(
            body: "Great run: 5:00/km with an easy band of 5:25–5:45/km. Keep that up.", tip: goodTip, for: tooFast))
    }

    func testMedicalWordsAreRejected() {
        XCTAssertFalse(NarrationCheck.accepts(
            body: "You ran 5:00/km when the easy band was 5:25–5:45/km. That is how injuries start.",
            tip: goodTip, for: tooFast))
    }

    func testARewordingDiesWithItsNote() {
        let note = tooFast
        let rewording = CoachNote.Rewording(of: note, body: "Other words.", tip: "Other tip.")
        XCTAssertEqual(note.reworded(by: rewording).body, "Other words.")
        XCTAssertTrue(note.reworded(by: rewording).isReworded)
        XCTAssertEqual(note.reworded(by: rewording).headline, note.headline)
        let another = CoachTemplates.note(for: RunReviewFacts(run: run(km: 5, pace: 335), asked: planDay(workout(.easy, km: 8))), units: .metric)
        XCTAssertEqual(another.reworded(by: rewording), another)
    }

    // MARK: - The ledger

    func testARunIsHeldAgainstWhatWasShownBeforeIt() {
        let morning = RunLedgerFile().recording(prescription: targetPrescription(km: 8), readiness: nil, runs: [],
                                                now: today.addingTimeInterval(-36_000), calendar: cal)
        let done = run(km: 8, pace: 335)
        let after = morning.recording(prescription: targetPrescription(km: 11), asked: targetPrescription(km: 9),
                                      readiness: nil, runs: [done], now: today.addingTimeInterval(3_600), calendar: cal)
            .recording(prescription: targetPrescription(km: 12), asked: targetPrescription(km: 9),
                       readiness: nil, runs: [done], now: today.addingTimeInterval(7_200), calendar: cal)
        XCTAssertEqual(after.day(today, calendar: cal)?.prescription?.distanceMeters, 12_000)
        XCTAssertEqual(after.day(today, calendar: cal)?.reviewable?.distanceMeters, 8_000)
        XCTAssertEqual(RunReviewFacts.verdicts(for: [done], ledger: after, calendar: cal), [done.id: .onPlan])
    }

    func testARunBeforeTheFirstRefreshIsHeldAgainstTheDayWithoutIt() {
        let done = run(km: 8, pace: 335)
        let file = RunLedgerFile().recording(prescription: targetPrescription(km: 11), asked: targetPrescription(km: 8),
                                             readiness: nil, runs: [done], now: today, calendar: cal)
        XCTAssertEqual(file.day(today, calendar: cal)?.reviewable?.distanceMeters, 8_000)
    }

    func testAnOldRowWithADailyTargetGivesNoVerdict() throws {
        let row = LedgerDay(day: cal.startOfDay(for: today), prescription: targetDay(km: 8), recordedAt: today)
        let done = run(km: 8, pace: 335)
        XCTAssertEqual(RunReviewFacts.verdicts(for: [done], ledger: RunLedgerFile(days: [row]), calendar: cal), [:])
        let plan = LedgerDay(day: cal.startOfDay(for: today), prescription: planDay(workout(.easy, km: 8)), recordedAt: today)
        XCTAssertEqual(RunReviewFacts.verdicts(for: [done], ledger: RunLedgerFile(days: [plan]), calendar: cal), [done.id: .onPlan])
    }

    func testAKeptVerdictStandsUntilALongerRunComes() {
        let day = LedgerDay(day: cal.startOfDay(for: today), prescription: nil, asked: planDay(workout(.easy, km: 8)), recordedAt: today)
        let done = run(km: 8, pace: 335)
        let ledger = RunLedgerFile(days: [day], runs: [
            LedgerRun(id: done.id, day: day.day, review: LedgerReview(verdict: .easyTooHard))])
        XCTAssertEqual(RunReviewFacts.verdicts(for: [done], ledger: ledger, calendar: cal)[done.id], .easyTooHard)
        let longer = run(km: 9, pace: 335, at: today.addingTimeInterval(7_200))
        let both = RunReviewFacts.verdicts(for: [done, longer], ledger: ledger, calendar: cal)
        XCTAssertEqual(both[done.id], .unplanned)
        XCTAssertEqual(both[longer.id], .onPlan)
    }

    func testAReviewIsKeptThroughLaterRefreshes() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let ledger = RunLedger(fileURL: url)
        let done = run(km: 8, pace: 335)
        await ledger.updateReview(of: done) { _ in LedgerReview(verdict: .tooFast) }
        await ledger.updateReview(of: done) { kept in
            var review = kept ?? LedgerReview(verdict: .onPlan)
            review.isAnnounced = true
            return review
        }
        await ledger.record(prescription: targetPrescription(km: 8), readiness: nil, runs: [done], now: today)
        let file = await RunLedger(fileURL: url).load()
        XCTAssertEqual(file.runs.count, 1)
        XCTAssertEqual(file.review(of: done.id), LedgerReview(verdict: .tooFast, isAnnounced: true))
    }

    func testARunWithoutAReviewStillDecodes() throws {
        let json = #"{"runs": [{"id": "6B29FC40-CA47-1067-B31D-00DD010662DA", "day": 0}]}"#
        XCTAssertEqual(try JSONDecoder().decode(RunLedgerFile.self, from: Data(json.utf8)).runs.count, 1)
    }
}
