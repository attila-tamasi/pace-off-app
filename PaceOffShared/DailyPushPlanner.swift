// DailyPushPlanner.swift
// Decides which of the three daily pushes go out today, when, and with what
// text. Pure and Sendable: NotificationScheduler only turns the result into
// one-shot notification requests, so every rule here is unit-tested.
//
// The pushes describe one day: its target, its plan workout. They are
// always scheduled for today's date only, and only for slots still ahead,
// so text from one day can never repeat on the next. The foreground refresh
// and the background task schedule each day afresh. In case neither runs
// before tomorrow's morning slot, a next-morning push goes out too; it
// names tomorrow's plan workout at most, never today's target.

import Foundation

public struct DailyPush: Codable, Equatable, Sendable {

    public enum Slot: String, Codable, Sendable, CaseIterable {
        /// Today's target, or the plan's rest-day note.
        case morning
        /// Reminder when today's run hasn't happened yet.
        case afternoon
        /// "Last call", only in a week that already has a skipped day.
        case evening
        /// Tomorrow's morning slot, replaced by the real morning push as
        /// soon as tomorrow's first refresh runs.
        case nextMorning
        // Days after the last run, scheduled ahead for a runner who has
        // stopped opening the app (`TrainingBreak.awayBody`).
        case awayWeek, awayTwoWeeks, awayThreeWeeks, awayMonth, awayTwoMonths

        /// Days after the last run an away nudge goes out.
        var awayDays: Int? {
            switch self {
            case .awayWeek: 7
            case .awayTwoWeeks: 14
            case .awayThreeWeeks: 21
            case .awayMonth: 30
            case .awayTwoMonths: 60
            default: nil
            }
        }
    }

    public let slot: Slot
    public let fireDate: Date
    public let body: String
    /// The push carries the "Just 10 minutes" button (`MinimumDay`).
    public let offersMinimum: Bool
    /// The run the push asks for: the forecast places it in the day in a
    /// morning push, and slows its paces in the heat in every one. Nil on a
    /// push without a run.
    public let run: RunForWeather?

    public init(slot: Slot, fireDate: Date, body: String, offersMinimum: Bool = false,
                run: RunForWeather? = nil) {
        self.slot = slot
        self.fireDate = fireDate
        self.body = body
        self.offersMinimum = offersMinimum
        self.run = run
    }

    /// The text that goes out. A push with a run slows the pace band in
    /// `body` for the heat ahead when it fires, and a morning one leads with
    /// when to run ("Dry and 12 °C 08:00–09:00; rain from 16:00."). With
    /// either, it names Apple Weather, as its terms ask. Without a forecast
    /// still fresh when the push fires, it's `body` as it stands. Kept apart
    /// from `body`, so a newer forecast can rewrite a push already scheduled.
    public func text(forecast: RunForecast?, calendar: Calendar = .current,
                     format: WeatherFormat = .runner, units: UnitFormatter = .runner) -> String {
        guard let run else { return body }
        let isMorning = slot == .morning || slot == .nextMorning
        let window = isMorning ? run.window(in: forecast, from: fireDate, calendar: calendar, format: format) : nil
        var text = body
        var quotesWeather = false
        if let fast = run.paceMinSecPerKm, let slow = run.paceMaxSecPerKm,
           let heat = run.feelsLikeC(in: forecast, from: fireDate, calendar: calendar)
               .flatMap({ HeatEasing(feelsLikeC: $0) }),
           let band = text.range(of: units.paceBand(minSecondsPerKm: fast, maxSecondsPerKm: slow)) {
            text.replaceSubrange(
                band, with: units.paceBand(minSecondsPerKm: heat.eased(fast), maxSecondsPerKm: heat.eased(slow)))
            text += " \(heat.note(format))."
            quotesWeather = true
        }
        if let window {
            text = "\(window.reason). \(text)"
            if window.goByEffort, run.hasPace { text += " \(RunWindow.effortNote)" }
            if window.isDark { text += " \(RunWindow.darkNote)" }
            quotesWeather = true
        }
        return quotesWeather ? "\(text) (\(RunWindow.attribution))" : text
    }
}

public struct DailyPushPlanner: Sendable {

    /// Local times of the three pushes. Hours come from the notification
    /// settings; the afternoon push fires at half past its hour.
    public struct Schedule: Equatable, Sendable {
        public let morningHour: Int
        public let afternoonHour: Int
        public let eveningHour: Int

        public static let defaultMorningHour = 8
        public static let defaultAfternoonHour = 17
        public static let defaultEveningHour = 21
        public static let afternoonMinute = 30

        /// Hours outside 1…23, such as the 0 an unset setting reads as,
        /// fall back to the defaults.
        public init(morningHour: Int, afternoonHour: Int, eveningHour: Int) {
            self.morningHour = (1...23).contains(morningHour) ? morningHour : Self.defaultMorningHour
            self.afternoonHour = (1...23).contains(afternoonHour) ? afternoonHour : Self.defaultAfternoonHour
            self.eveningHour = (1...23).contains(eveningHour) ? eveningHour : Self.defaultEveningHour
        }

        /// The hours the runner set, the defaults where they set none.
        public static func stored(in defaults: UserDefaults?) -> Schedule {
            Schedule(morningHour: defaults?.integer(forKey: AppGroup.Keys.notificationMorningHour) ?? 0,
                     afternoonHour: defaults?.integer(forKey: AppGroup.Keys.notificationAfternoonHour) ?? 0,
                     eveningHour: defaults?.integer(forKey: AppGroup.Keys.notificationEveningHour) ?? 0)
        }

        /// The local time a slot fires at, the one place the settings
        /// screen and the planner both read: the afternoon push goes at
        /// half past its hour, the others on the hour.
        public func time(of slot: DailyPush.Slot) -> (hour: Int, minute: Int) {
            switch slot {
            case .morning, .nextMorning: return (morningHour, 0)
            case .afternoon:             return (afternoonHour, Self.afternoonMinute)
            case .evening:               return (eveningHour, 0)
            default:                     return (morningHour, 0)
            }
        }

        /// Where the search for the day's window starts at `now`: the morning
        /// push, or now once that's gone. Before it the runner's day hasn't
        /// begun.
        public func windowStart(now: Date, calendar: Calendar = .current) -> Date {
            let morning = calendar.date(bySettingHour: morningHour, minute: 0, second: 0, of: now) ?? now
            return max(now, morning)
        }

        public static let standard = Schedule(
            morningHour: defaultMorningHour,
            afternoonHour: defaultAfternoonHour,
            eveningHour: defaultEveningHour
        )
    }

    public struct Inputs: Sendable {
        public let now: Date
        /// Today's push line (canned `VoiceCopy` or its Apple Intelligence rewrite).
        public let body: String
        public let runs: [RunRecord]
        /// The active training plan, used to tell planned rest days from skips.
        public let plan: TrainingPlan?
        /// Today's plan status, nil without an active plan.
        public let planStatus: PlanDayStatus?
        /// The day's one prescription. On a plan run day the pushes name
        /// its run, as readiness changed it, and nothing else.
        public let prescription: DayPrescription?
        /// Calendar days since the last run, 0 with one today. Nil sends
        /// no word about a break.
        public let daysSinceLastRun: Int?
        /// The strongest thing that changed the day (`DayReasoning.pushLead`),
        /// which the morning push leads with. Nil on an ordinary day.
        public let leadReason: DayReason?
        public let schedule: Schedule
        /// The runner's unit for the distances and paces the pushes name.
        public let units: UnitFormatter

        public init(now: Date,
                    body: String,
                    runs: [RunRecord],
                    plan: TrainingPlan?,
                    planStatus: PlanDayStatus?,
                    prescription: DayPrescription? = nil,
                    daysSinceLastRun: Int? = nil,
                    leadReason: DayReason? = nil,
                    schedule: Schedule = .standard,
                    units: UnitFormatter = .metric) {
            self.now = now
            self.body = body
            self.runs = runs
            self.plan = plan
            self.planStatus = planStatus
            self.prescription = prescription
            self.daysSinceLastRun = daysSinceLastRun
            self.leadReason = leadReason
            self.schedule = schedule
            self.units = units
        }
    }

    private let calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    /// Whether the daily pushes are on: the Profile switch, stored in App
    /// Group defaults. Never set reads as on, the way onboarding leaves it.
    public static func pushesEnabled(in defaults: UserDefaults?) -> Bool {
        (defaults?.object(forKey: AppGroup.Keys.notificationsEnabled) as? Bool) ?? true
    }

    /// Today's pushes, in firing order, leaving out slots that have passed,
    /// then the next-morning push.
    public func pushes(for inputs: Inputs) -> [DailyPush] {
        // Unwell: a rest day whatever the plan said, with one morning push.
        let unwell = inputs.prescription?.adjustment == .restForUnwell
        // Ten easy minutes by the runner's own choice, and nothing else.
        let minimum = inputs.prescription?.adjustment == .minimumByChoice
        let isPlanRestDay = unwell || (inputs.planStatus?.isRestDay ?? false)
        let planWorkout = isPlanRestDay ? nil : inputs.planStatus?.workout
        // The plan's run as the day's prescription has it: eased or cut
        // when readiness changed it.
        let planRun = inputs.prescription.flatMap { $0.source == .plan && $0.kind == .run ? $0 : nil }
        // With a plan workout today, the day is done when that workout is;
        // without one, any run counts. A short shakeout doesn't tick off a
        // planned long run.
        let doneToday: Bool
        if minimum {
            doneToday = inputs.prescription?.isDone ?? false
        } else if let planRun {
            doneToday = planRun.isDone
        } else if planWorkout != nil {
            doneToday = inputs.planStatus?.isCompleted ?? false
        } else {
            doneToday = inputs.runs.contains(where: { calendar.isDate($0.startDate, inSameDayAs: inputs.now) })
        }

        // A session already logged in Health drops out of the pushes.
        let strength = unwell || minimum ? nil : inputs.planStatus?.pendingStrength
        let trainingBreak = TrainingBreak(days: inputs.daysSinceLastRun)
        var body = inputs.body
        // The morning push says why first; the reminders later say it after.
        var morningBody: String?
        let lead = minimum || trainingBreak != nil ? nil : inputs.leadReason?.pushText
        if minimum {
            // The voice line says it all: no plan workout, no word of a break.
        } else if let planRun, let run = planRun.withoutHeat.runWorkout {
            // The prescription alone, so a push never names two distances,
            // and its paces before the heat: `DailyPush.text` slows them for
            // the hours each push is about.
            body = "\(Self.planLine(run, then: strength, units: inputs.units))."
            morningBody = lead.map { "\($0) \(body)" }
            if let trainingBreak {
                body = "\(trainingBreak.headline). \(body)"
            } else if let note = planRun.adjustmentNote {
                body += " \(note)."
            }
            if let note = planRun.capNote(in: inputs.units) {
                body += " \(note)."
                morningBody = morningBody.map { "\($0) \(note)." }
            }
        } else if let planWorkout {
            body = "\(Self.planLine(planWorkout, then: strength, units: inputs.units)). \(body)"
        } else {
            morningBody = lead.map { "\($0) \(body)" }
        }

        var pushes: [DailyPush] = []

        if isPlanRestDay {
            // No run push; a strength day's morning push names the session,
            // and once it's logged there's nothing to say.
            if unwell {
                pushes.append(DailyPush(
                    slot: .morning,
                    fireDate: time(of: .morning, in: inputs.schedule, on: inputs.now),
                    body: Self.unwellBody
                ))
            } else if !(inputs.planStatus?.isStrengthCompleted ?? false) {
                pushes.append(DailyPush(
                    slot: .morning,
                    fireDate: time(of: .morning, in: inputs.schedule, on: inputs.now),
                    body: strength.map(Self.strengthDayBody)
                        ?? (trainingBreak == nil ? Self.restDayBody : inputs.body)
                ))
            }
        } else if let planWorkout, planWorkout.kind == .race {
            // Race day: one morning push about the race, no daily target
            // and no reminders.
            if !doneToday {
                pushes.append(DailyPush(
                    slot: .morning,
                    fireDate: time(of: .morning, in: inputs.schedule, on: inputs.now),
                    body: Self.raceDayBody(planWorkout, units: inputs.units)
                ))
            }
        } else if doneToday, let strength {
            // The run is done and the session isn't: one reminder for it,
            // in the afternoon slot, or the evening one once that's passed.
            let slot = [DailyPush.Slot.afternoon, .evening].first {
                time(of: $0, in: inputs.schedule, on: inputs.now) > inputs.now
            }
            if let slot {
                pushes.append(DailyPush(
                    slot: slot,
                    fireDate: time(of: slot, in: inputs.schedule, on: inputs.now),
                    body: Self.strengthLeftBody(strength)
                ))
            }
        } else if !doneToday {
            let run = inputs.prescription.flatMap { RunForWeather($0) }
            pushes.append(DailyPush(
                slot: .morning,
                fireDate: time(of: .morning, in: inputs.schedule, on: inputs.now),
                body: morningBody ?? body,
                run: run
            ))
            pushes.append(DailyPush(
                slot: .afternoon,
                fireDate: time(of: .afternoon, in: inputs.schedule, on: inputs.now),
                body: "Reminder: \(body)",
                offersMinimum: inputs.prescription?.canBeMinimum ?? false,
                run: run
            ))
            // A run and walk plan never calls a day skipped.
            if inputs.plan?.runWalk == nil, skippedDaysThisWeek(runs: inputs.runs, plan: inputs.plan, now: inputs.now) > 0 {
                pushes.append(DailyPush(
                    slot: .evening,
                    fireDate: time(of: .evening, in: inputs.schedule, on: inputs.now),
                    body: "Last call. \(body)",
                    run: run
                ))
            }
        }

        pushes = pushes.filter { $0.fireDate > inputs.now }

        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: inputs.now) {
            let next = nextMorning(plan: inputs.plan, tomorrow: tomorrow,
                                   trainingBreak: TrainingBreak(days: inputs.daysSinceLastRun.map { $0 + 1 }),
                                   units: inputs.units)
            pushes.append(DailyPush(
                slot: .nextMorning,
                fireDate: time(of: .nextMorning, in: inputs.schedule, on: tomorrow),
                body: next.body,
                run: unwell ? nil : next.run
            ))
            if !unwell {
                pushes += awayPushes(for: inputs, after: tomorrow)
            }
        }
        return pushes
    }

    /// The nudges a week, two, three, a month and two months after the last
    /// run, those later than `tomorrow`.
    private func awayPushes(for inputs: Inputs, after tomorrow: Date) -> [DailyPush] {
        guard let gap = inputs.daysSinceLastRun, gap < TrainingBreak.unknownDays else { return [] }
        return DailyPush.Slot.allCases.compactMap { slot in
            guard let days = slot.awayDays, days - gap > 1,
                  let day = calendar.date(byAdding: .day, value: days - gap, to: inputs.now)
            else { return nil }
            return DailyPush(slot: slot, fireDate: time(of: slot, in: inputs.schedule, on: day),
                             body: TrainingBreak.awayBody(days: days))
        }
    }

    static let restDayBody = "Rest day on your plan. Recovery is training too."
    static let newDayBody = "New day, new target. Open Pace Off to see yours."

    /// "Strength day on your plan: Kettlebell · 35 min. No run today."
    static func strengthDayBody(_ session: StrengthSession) -> String {
        "Strength day on your plan: \(session.summary). No run today."
    }

    /// "Run done. Strength left today: Kettlebell · 35 min."
    static func strengthLeftBody(_ session: StrengthSession) -> String {
        "Run done. Strength left today: \(session.summary)."
    }

    /// "Today's plan: 8.0 km · 5:25–5:45/km", with ", then strength
    /// (Kettlebell · 35 min)" when a session follows the run.
    static func planLine(_ workout: Workout, then strength: StrengthSession?,
                         units: UnitFormatter = .metric) -> String {
        let line = "Today's plan: \(workout.summary(in: units))"
        return strength.map { "\(line), then strength (\($0.summary))" } ?? line
    }

    /// The morning push on a day the runner said they're unwell.
    static let unwellBody = "You said you're unwell, so no run today. Rest and get well."

    /// "Race day · 21.1 km. Start controlled and let the taper work."
    static func raceDayBody(_ race: Workout, units: UnitFormatter = .metric) -> String {
        "\(race.headline(in: units)). Start controlled and let the taper work."
    }

    /// Tomorrow's plan workout when there is one, else a nudge to open the
    /// app, and the run the forecast can place. Today's target never carries
    /// over.
    private func nextMorning(plan: TrainingPlan?, tomorrow: Date, trainingBreak: TrainingBreak?,
                             units: UnitFormatter) -> (body: String, run: RunForWeather?) {
        let newDay = trainingBreak.map {
            String(localized: "\($0.headline). One easy run ends it. Open Pace Off for today's.")
        } ?? Self.newDayBody
        // Midday, so the plan's own calendar lands on the same day.
        let midday = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        guard let day = plan?.todayDay(today: midday) else { return (newDay, .unknown) }
        let workout = day.workout
        if workout.kind == .rest { return (day.strength.map(Self.strengthDayBody) ?? Self.restDayBody, nil) }
        if workout.kind == .race { return (Self.raceDayBody(workout, units: units), nil) }
        // Today's refresh will cut the plan's run after a long break, so
        // this push doesn't name its distance.
        if let trainingBreak, trainingBreak.days >= TrainingBreak.easePlanFromDays { return (newDay, .unknown) }
        return ("\(Self.planLine(workout, then: day.strength, units: units)). Open Pace Off for your target.",
                RunForWeather(workout))
    }

    /// Days earlier this week (Monday-based, as the training plan's weeks)
    /// without a run. A day the active plan marks as rest isn't a skip.
    public func skippedDaysThisWeek(runs: [RunRecord], plan: TrainingPlan?, now: Date) -> Int {
        var mondayFirst = calendar
        mondayFirst.firstWeekday = 2
        guard let weekStart = mondayFirst.dateInterval(of: .weekOfYear, for: now)?.start else { return 0 }
        let today = calendar.startOfDay(for: now)

        var skipped = 0
        var day = calendar.startOfDay(for: weekStart)
        while day < today {
            let ran = runs.contains { calendar.isDate($0.startDate, inSameDayAs: day) }
            // Midday, so the plan's own calendar lands on the same day.
            let midday = calendar.date(byAdding: .hour, value: 12, to: day) ?? day
            let plannedRest = plan?.todayWorkout(today: midday)?.kind == .rest
            if !ran && !plannedRest {
                skipped += 1
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return skipped
    }

    private func time(of slot: DailyPush.Slot, in schedule: Schedule, on day: Date) -> Date {
        let (hour, minute) = schedule.time(of: slot)
        return time(hour, minute, on: day)
    }

    private func time(_ hour: Int, _ minute: Int, on day: Date) -> Date {
        calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }
}
