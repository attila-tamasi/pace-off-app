// WatchDay.swift
// The day as the iPhone hands it to our watch app: the prescription, its
// steps, the readiness verdict and the runner's unit, worked out on the
// phone. The App Group doesn't reach across the two devices, so this
// travels through WatchConnectivity (`WatchDaySender` on the phone,
// `WatchDayReceiver` on the watch). The watch decides nothing: it draws
// this, and adds only the run it recorded itself. Pure and Sendable.

import Foundation

public struct WatchDay: Codable, Equatable, Sendable {

    /// When the phone worked the day out. A day from an earlier date is
    /// never shown as today's (`asOf`).
    public let computedAt: Date
    public let kind: DayPrescription.Kind
    /// "Threshold", "Today's run", "Rest".
    public let title: String
    /// Nil on rest and strength days.
    public let distanceMeters: Double?
    /// The time to run, when the day asks for time (`MinimumDay`). The
    /// distance is then an estimate and isn't shown.
    public let durationSeconds: Double?
    /// Pace band in seconds per km, nil when the run is by feel.
    public let paceMinSecPerKm: Double?
    public let paceMaxSecPerKm: Double?
    /// Why today differs from the plan, each one sentence.
    public let notes: [String]
    public let voiceLine: String?
    /// "Kettlebell · 35 min", nil without a session.
    public let strengthSummary: String?
    /// Health already holds the day's run, or on a strength day its session.
    public let isDone: Bool
    /// The share of the distance that counts as done, as the phone judges it.
    public let completionFraction: Double
    public let readinessLevel: ReadinessLevel?
    public let readinessSentence: String?
    public let unit: DistanceUnit
    /// The plan run's steps, nil without a plan run and for a race.
    public let blocks: WorkoutBlocks?

    public init(computedAt: Date,
                kind: DayPrescription.Kind,
                title: String,
                distanceMeters: Double? = nil,
                paceMinSecPerKm: Double? = nil,
                paceMaxSecPerKm: Double? = nil,
                notes: [String] = [],
                voiceLine: String? = nil,
                strengthSummary: String? = nil,
                isDone: Bool = false,
                completionFraction: Double = DayPrescription.planCompletionFraction,
                readinessLevel: ReadinessLevel? = nil,
                readinessSentence: String? = nil,
                unit: DistanceUnit = .kilometers,
                blocks: WorkoutBlocks? = nil,
                durationSeconds: Double? = nil) {
        self.computedAt = computedAt
        self.kind = kind
        self.title = title
        self.distanceMeters = distanceMeters
        self.paceMinSecPerKm = paceMinSecPerKm
        self.paceMaxSecPerKm = paceMaxSecPerKm
        self.notes = notes
        self.voiceLine = voiceLine
        self.strengthSummary = strengthSummary
        self.isDone = isDone
        self.completionFraction = completionFraction
        self.readinessLevel = readinessLevel
        self.readinessSentence = readinessSentence
        self.unit = unit
        self.blocks = blocks
        self.durationSeconds = durationSeconds
    }

    /// The day as a refresh worked it out.
    ///
    /// - Parameters:
    ///   - plan: the active plan, for the run's steps.
    ///   - strengthDone: a strength workout in Health covered the session.
    public init(prescription: DayPrescription,
                plan: TrainingPlan?,
                strengthDone: Bool,
                voiceLine: String?,
                readiness: DailyReadiness?,
                units: UnitFormatter,
                now: Date = Date()) {
        let title: String
        switch prescription.kind {
        case .rest: title = String(localized: "Rest")
        case .strength: title = String(localized: "Strength")
        case .race: title = WorkoutKind.race.displayName
        case .run: title = prescription.workoutKind?.displayName ?? String(localized: "Today's run")
        }
        let blocks = plan.flatMap { plan in
            prescription.runWorkout.flatMap {
                WorkoutBlocks.make($0, goal: plan.goal, tier: plan.tier,
                                   easyPace: prescription.easyPaceBand(in: plan, today: now))
            }
        }
        self.init(computedAt: now,
                  kind: prescription.kind,
                  title: title,
                  distanceMeters: prescription.distanceMeters,
                  paceMinSecPerKm: prescription.paceMinSecPerKm,
                  paceMaxSecPerKm: prescription.paceMaxSecPerKm,
                  notes: [prescription.adjustmentNote, prescription.capNote(in: units),
                          prescription.heat?.note()].compactMap { $0 },
                  voiceLine: voiceLine,
                  strengthSummary: prescription.strength?.summary,
                  isDone: prescription.kind == .strength ? strengthDone : prescription.isDone,
                  completionFraction: prescription.durationSeconds.flatMap { asked in
                      prescription.doneSeconds.map { $0 / asked }
                  } ?? (prescription.source == .plan ? DayPrescription.planCompletionFraction
                      : DayPrescription.targetCompletionFraction),
                  readinessLevel: readiness?.level,
                  readinessSentence: readiness?.sentence,
                  unit: units.unit,
                  blocks: blocks,
                  durationSeconds: prescription.durationSeconds)
    }

    // MARK: - Reading it

    /// Whether the day asks for a run.
    public var isRunDay: Bool { distanceMeters != nil }

    /// What the day asks for, as a number and its unit: "9" and "km", or
    /// "10" and "min". Nil on rest and strength days.
    public func goal(in units: UnitFormatter) -> (number: String, unit: String)? {
        if let durationSeconds {
            return ("\(Int((durationSeconds / 60).rounded()))", String(localized: "min"))
        }
        return distanceMeters.map { (units.number($0), units.unit.symbol) }
    }

    /// `goal` on one line: "9 km", "10 min".
    public func goalText(in units: UnitFormatter) -> String? {
        goal(in: units).map { "\($0.number) \($0.unit)" }
    }

    /// "4:35–4:45/km", nil when the run is by feel.
    public func paceText(in units: UnitFormatter) -> String? {
        guard let fast = paceMinSecPerKm, let slow = paceMaxSecPerKm else { return nil }
        return units.paceBand(minSecondsPerKm: fast, maxSecondsPerKm: slow)
    }

    /// The day at `now`: nil once it's from an earlier date.
    public func asOf(_ now: Date, calendar: Calendar = .current) -> WatchDay? {
        calendar.isDate(computedAt, inSameDayAs: now) ? self : nil
    }

    /// Whether `run` covers the day, by the phone's rule: its time when the
    /// day asks for time, else its distance.
    public func isMet(by run: RunRecord) -> Bool {
        guard let durationSeconds else { return isMet(byRunMeters: run.distanceMeters) }
        return run.durationSeconds >= durationSeconds * completionFraction
    }

    /// Whether a run of `meters` covers a day that asks for distance.
    public func isMet(byRunMeters meters: Double) -> Bool {
        guard durationSeconds == nil, let distanceMeters, distanceMeters > 0 else { return false }
        return meters >= distanceMeters * completionFraction
    }

    /// Whether the day is done, counting a run the watch recorded that the
    /// phone may not have read from Health yet.
    public func isDone(lastWatchRun run: RunRecord?, calendar: Calendar = .current) -> Bool {
        if isDone { return true }
        guard let run, calendar.isDate(run.startDate, inSameDayAs: computedAt) else { return false }
        return isMet(by: run)
    }

    // MARK: - Between the devices

    /// What the phone tells the watch: today's day, or that the runner
    /// deleted their data and the watch must forget them too.
    public enum Message: Equatable, Sendable {
        case day(WatchDay)
        case erase
    }

    private static let dayKey = "day"
    private static let eraseKey = "erase"

    /// The WatchConnectivity application context for `message`.
    public static func context(for message: Message) -> [String: Any] {
        switch message {
        case .day(let day):
            guard let data = try? JSONEncoder().encode(day) else { return [:] }
            return [dayKey: data]
        case .erase:
            return [eraseKey: true]
        }
    }

    /// Nil for an empty context, or one this version can't read.
    public static func message(from context: [String: Any]) -> Message? {
        if context[eraseKey] as? Bool == true { return .erase }
        guard let data = context[dayKey] as? Data,
              let day = try? JSONDecoder().decode(WatchDay.self, from: data) else { return nil }
        return .day(day)
    }

    // MARK: - On the watch

    /// Keeps the day for the app and its complications, with the runner's
    /// unit where `UnitFormatter.runner` reads it.
    public func save(to defaults: UserDefaults?) {
        guard let defaults, let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: AppGroup.Keys.watchDay)
        DistanceUnit.save(unit, in: defaults)
    }

    public static func load(from defaults: UserDefaults?) -> WatchDay? {
        defaults?.data(forKey: AppGroup.Keys.watchDay)
            .flatMap { try? JSONDecoder().decode(WatchDay.self, from: $0) }
    }

    public static func saveLastRun(_ run: RunRecord, to defaults: UserDefaults?) {
        guard let defaults, let data = try? JSONEncoder().encode(run) else { return }
        defaults.set(data, forKey: AppGroup.Keys.watchLastRun)
    }

    public static func loadLastRun(from defaults: UserDefaults?) -> RunRecord? {
        defaults?.data(forKey: AppGroup.Keys.watchLastRun)
            .flatMap { try? JSONDecoder().decode(RunRecord.self, from: $0) }
    }
}
