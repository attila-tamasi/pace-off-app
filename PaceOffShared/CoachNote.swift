// CoachNote.swift
// The coach's words after a run: a headline, two or three sentences and a
// tip. `CoachTemplates` writes them from `RunReviewFacts`, for every runner.
// Where Apple Intelligence runs, the model may reword the body and the tip,
// never the headline, and only when `NarrationCheck` accepts it.
//
// The templates write every number in digits and use no number words
// ("one", "half", "first"): the check counts those too, and a stray one
// would turn good rewordings away.

import Foundation

public struct CoachNote: Sendable, Equatable {

    /// A model's wording of a note, with the words it was made from, so it
    /// never outlives them.
    public struct Rewording: Codable, Sendable, Equatable {
        public let originalBody: String
        public let originalTip: String
        public let body: String
        public let tip: String

        public init(of note: CoachNote, body: String, tip: String) {
            originalBody = note.body
            originalTip = note.tip
            self.body = body
            self.tip = tip
        }
    }

    public let verdict: RunVerdict
    public let headline: String
    public let body: String
    public let tip: String
    public let isReworded: Bool

    public init(verdict: RunVerdict, headline: String, body: String, tip: String, isReworded: Bool = false) {
        self.verdict = verdict
        self.headline = headline
        self.body = body
        self.tip = tip
        self.isReworded = isReworded
    }

    /// The note in the model's words; unchanged when they were made from
    /// another note.
    public func reworded(by rewording: Rewording?) -> CoachNote {
        guard let rewording, rewording.originalBody == body, rewording.originalTip == tip else { return self }
        return CoachNote(verdict: verdict, headline: headline, body: rewording.body, tip: rewording.tip,
                         isReworded: true)
    }
}

public enum CoachTemplates {

    public static func note(for facts: RunReviewFacts, units: UnitFormatter) -> CoachNote {
        let words = words(facts, units)
        return CoachNote(verdict: facts.verdict, headline: words.headline ?? facts.verdict.label,
                         body: words.body, tip: words.tip)
    }

    private typealias Words = (headline: String?, body: String, tip: String)

    private static func words(_ facts: RunReviewFacts, _ units: UnitFormatter) -> Words {
        switch facts.verdict {
        case .onPlan: onPlan(facts, units)
        case .cutShort: cutShort(facts, units)
        case .wentLong: wentLong(facts, units)
        case .tooFast: tooFast(facts, units)
        case .tooSlow: tooSlow(facts, units)
        case .easyTooHard: easyTooHard(facts)
        case .unplanned: unplanned(facts, units)
        }
    }

    // MARK: - Done

    private static func onPlan(_ facts: RunReviewFacts, _ units: UnitFormatter) -> Words {
        let asked = facts.asked
        let distance = units.distance(facts.distanceMeters)
        if asked.kind == .race {
            let time = BestEffortLog.formatTime(facts.durationSeconds)
            return (String(localized: "Race done"),
                    String(localized: "\(distance) in \(time). Whatever the clock says, you trained for this and you finished it."),
                    String(localized: "Nothing hard for the next days. Walk, sleep, eat."))
        }
        if asked.adjustment == .minimumByChoice {
            return (String(localized: "You got out the door"),
                    String(localized: "\(minutes(facts.durationSeconds)) min on a day you didn't feel like running. The day counts."),
                    String(localized: "Remember this the next time the couch wins the argument."))
        }
        if asked.durationSeconds != nil {
            return (String(localized: "Session done"),
                    String(localized: "\(minutes(facts.durationSeconds)) min done. Sessions like this are what gets you running without the walk breaks."),
                    String(localized: "Leave a day before the next session, so your legs catch up."))
        }

        let kind = asked.workoutKind
        // Nobody measured a hard session's pace: say it's done, not that
        // it went to plan.
        let headline = (asked.hasLongEfforts && facts.fastestKmSeconds == nil) || kind == .interval
            ? String(localized: "Session done") : nil
        var body: String
        if let band = facts.paceBand, let pace = facts.averagePace, asked.isEvenPaced {
            let bandText = units.paceBand(minSecondsPerKm: band.lowerBound, maxSecondsPerKm: band.upperBound)
            let paceText = units.pace(secondsPerKm: pace)
            if pace > band.upperBound {
                body = String(localized: "\(distance) at \(paceText), a little slower than the \(bandText) you were given. On an easy day that's fine.")
            } else if pace < band.lowerBound {
                body = String(localized: "\(distance) at \(paceText), at the quick end of the \(bandText) you were given.")
            } else {
                body = String(localized: "\(distance) at \(paceText), inside the \(bandText) you were given.")
            }
        } else if let band = facts.paceBand, let fastest = facts.fastestKmSeconds, asked.hasLongEfforts {
            let bandText = units.paceBand(minSecondsPerKm: band.lowerBound, maxSecondsPerKm: band.upperBound)
            body = String(localized: "\(distance) done. Your quickest stretch ran at \(units.pace(secondsPerKm: fastest)); the hard part was set at \(bandText).")
        } else if let askedMeters = asked.distanceMeters {
            body = String(localized: "\(distance) run, \(units.distance(askedMeters)) asked. Done.")
        } else {
            body = String(localized: "\(distance) done.")
        }

        if let fade = fadeSentence(facts, units) {
            return (nil, "\(body) \(fade)", String(localized: "Start the next run slower than feels right, and finish it strong."))
        }
        switch kind {
        case .long?:
            return (nil, body + " " + String(localized: "Long and calm is how endurance gets built."),
                    String(localized: "Eat and drink soon, and keep the next run easy."))
        case .easy?, .strides?:
            return (nil, body + " " + String(localized: "Easy days done right carry the hard days."),
                    String(localized: "Keep the next easy run just as calm."))
        case .tempo?, .threshold?, .interval?, .marathonPace?:
            return (headline, body + " " + String(localized: "Hard sessions like this move your race pace."),
                    String(localized: "Now recover. The work sinks in while you rest."))
        default:
            return (nil, body + " " + String(localized: "That's how fitness is built: the asked run, done."),
                    String(localized: "Sleep well and come back for the next target."))
        }
    }

    // MARK: - Not as asked

    private static func cutShort(_ facts: RunReviewFacts, _ units: UnitFormatter) -> Words {
        if facts.asked.kind == .race, let asked = facts.asked.distanceMeters {
            return (String(localized: "Race not finished"),
                    String(localized: "\(units.distance(facts.distanceMeters)) of \(units.distance(asked)). It happens to every runner who races, and the training is still in your legs."),
                    String(localized: "Rest a few days, then pick the next race."))
        }
        let tip = String(localized: "If something hurt, stopping was right. If not, start slower next time and finish.")
        if let seconds = facts.asked.doneSeconds ?? facts.asked.durationSeconds {
            return (nil,
                    String(localized: "\(minutes(facts.durationSeconds)) min, and \(minutes(seconds)) min would have counted. You started, and that was the hard part."),
                    tip)
        }
        let asked = facts.asked.distanceMeters ?? 0
        return (nil,
                String(localized: "\(units.distance(facts.distanceMeters)) of the \(units.distance(asked)) asked. A short run beats no run, but short runs don't get you to your goal. Don't add the rest to tomorrow."),
                tip)
    }

    private static func wentLong(_ facts: RunReviewFacts, _ units: UnitFormatter) -> Words {
        let distance = units.distance(facts.distanceMeters)
        let asked = units.distance(facts.asked.distanceMeters ?? 0)
        let tip = String(localized: "Make the next run easy, and let your targets add the distance.")
        if facts.asked.cappedAtMeters != nil {
            return (nil,
                    String(localized: "\(distance), and \(asked) was the limit today, set by your longest run of the last 30 days. Big jumps in a single run are where runners get hurt."),
                    tip)
        }
        return (nil,
                String(localized: "\(distance), and \(asked) was asked. Strong legs, but the extra comes out of your next session."),
                tip)
    }

    private static func tooFast(_ facts: RunReviewFacts, _ units: UnitFormatter) -> Words {
        let pace = units.pace(secondsPerKm: facts.averagePace ?? 0)
        let band = units.paceBand(minSecondsPerKm: facts.paceBand?.lowerBound ?? 0,
                                  maxSecondsPerKm: facts.paceBand?.upperBound ?? 0)
        let body = facts.asked.workoutKind == .long
            ? String(localized: "\(pace) on a long run set at \(band). Long runs build endurance when they're calm. Raced, they only make you tired.")
            : String(localized: "\(pace) on an easy run set at \(band). Easy runs only work when they're easy. Save the speed for the hard sessions.")
        let fade = fadeSentence(facts, units).map { " \($0)" } ?? ""
        return (nil, body + fade, String(localized: "Next time, start slower than feels right and check your watch early."))
    }

    private static func tooSlow(_ facts: RunReviewFacts, _ units: UnitFormatter) -> Words {
        let band = units.paceBand(minSecondsPerKm: facts.paceBand?.lowerBound ?? 0,
                                  maxSecondsPerKm: facts.paceBand?.upperBound ?? 0)
        if facts.asked.isEvenPaced {
            return (nil,
                    String(localized: "\(units.pace(secondsPerKm: facts.averagePace ?? 0)), set at \(band). The distance is done, and on an easy day slow costs you nothing."),
                    String(localized: "If it felt hard even at that pace, tap Tired on Today tomorrow morning."))
        }
        return (nil,
                String(localized: "Your quickest stretch ran at \(units.pace(secondsPerKm: facts.fastestKmSeconds ?? 0)), and the hard part was set at \(band). The distance is done, the pace didn't come."),
                String(localized: "Tired legs or a hilly route can do this. Come to the next hard session rested."))
    }

    private static func easyTooHard(_ facts: RunReviewFacts) -> Words {
        let percent = Int(((facts.shareAboveZone2 ?? 0) * 100).rounded())
        return (nil,
                String(localized: "\(percent)% of this run was above zone 2, and it was meant to be easy. That's too hard to recover from and too soft to make you faster."),
                String(localized: "Slow down until you can talk in full sentences. Walk the hills if you have to."))
    }

    private static func unplanned(_ facts: RunReviewFacts, _ units: UnitFormatter) -> Words {
        let distance = units.distance(facts.distanceMeters)
        let tip = String(localized: "Take the next rest day as rest.")
        if facts.asked.adjustment == .restForUnwell {
            return (nil, String(localized: "\(distance) on a day you said you're unwell. Fitness can wait a few days."),
                    String(localized: "Rest until you feel well again. Then start easy."))
        }
        switch facts.asked.kind {
        case .rest:
            return (nil, String(localized: "\(distance) on a rest day. Rest is when the training sinks in, so this run wasn't free."), tip)
        case .strength:
            return (nil, String(localized: "\(distance) on a strength day. Your legs had their work today already."), tip)
        case .run, .race:
            return (nil, String(localized: "\(distance) beside today's main run. It all adds to the load on your legs."),
                    String(localized: "Keep the next run easy if your legs feel heavy."))
        }
    }

    // MARK: - Pieces

    /// Only where an even pace was the job: a session's last third is its
    /// cool-down.
    private static func fadeSentence(_ facts: RunReviewFacts, _ units: UnitFormatter) -> String? {
        guard facts.asked.isEvenPaced || facts.asked.workoutKind == nil,
              let fade = facts.fadeSecondsPerKm, fade > PaceDecayAnalyser.fadeSeconds else { return nil }
        let seconds = Int(units.secondsPerUnit(secondsPerKm: fade).rounded())
        return String(localized: "You slowed by \(seconds) s/\(units.unit.symbol) toward the end, so the start was too quick.")
    }

    private static func minutes(_ seconds: Double) -> Int { Int((seconds / 60).rounded(.down)) }
}
