// NarrationCheck.swift
// Decides whether a language model's rewording of a line may be shown in
// its place. The model may change the words, never the advice: a rewrite
// is accepted only when it carries exactly the numbers of the original
// (each as often, in any order), stays within a length cap and has no dash
// between its clauses, as the app's own copy has none. Anything else falls
// back to the original line.

import Foundation

public enum NarrationCheck {

    /// Longest rewrite shown; a push body gets hard to read past it.
    public static let defaultMaxLength = 140

    /// True when `candidate` may replace `original`.
    public static func accepts(_ candidate: String, for original: String,
                               maxLength: Int = defaultMaxLength) -> Bool {
        let text = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= maxLength, !hasClauseDash(text) else { return false }
        return numbers(in: text) == numbers(in: original)
            && numberWords(in: text) == numberWords(in: original)
    }

    /// True when `body` and `tip` may replace the words of a coach's note.
    /// Stricter than a single line: the numbers keep their order, so what
    /// was run and what was asked can't trade places; every unit stays; and
    /// the words don't argue with the verdict or play doctor.
    public static func accepts(body: String, tip: String, for note: CoachNote) -> Bool {
        func fits(_ candidate: String, _ original: String) -> Bool {
            accepts(candidate, for: original, maxLength: original.count * 3 / 2 + 20)
                && numbersInOrder(candidate) == numbersInOrder(original)
                && unitSigns(in: candidate) == unitSigns(in: original)
        }
        guard fits(body, note.body), fits(tip, note.tip) else { return false }
        let words = "\(body) \(tip)".lowercased()
        let original = "\(note.body) \(note.tip)".lowercased()
        return !(medicalWords + note.verdict.contradictions).contains { words.contains($0) && !original.contains($0) }
    }

    /// "/km", "%", "km", "min" and the like, as often as they appear.
    static func unitSigns(in text: String) -> [String] {
        let percents = text.filter { $0 == "%" }.map(String.init)
        let words = text.split { !$0.isLetter && $0 != "/" }.map(String.init)
        return (percents + words.filter { units.contains($0) }).sorted()
    }

    private static let units: Set<String> = ["km", "mi", "/km", "/mi", "min", "s", "bpm"]

    private static let medicalWords = ["injur", "diagnos", "treat", "medic", "doctor", "disease", "symptom", "cure", "heal"]

    /// An em dash anywhere, or an en dash with spaces around it. An en dash
    /// inside a range ("5:25–5:45") is fine.
    static func hasClauseDash(_ text: String) -> Bool {
        text.contains("\u{2014}") || text.contains(" \u{2013} ")
    }

    /// Every number written in digits, as written, sorted: "8.0 km ·
    /// 5:25–5:45/km" gives ["5:25", "5:45", "8.0"]. A decimal point or a
    /// colon joins digits into one number; anything else separates them.
    static func numbers(in text: String) -> [String] { numbersInOrder(text).sorted() }

    static func numbersInOrder(_ text: String) -> [String] {
        let chars = Array(text)
        var found: [String] = []
        var i = 0
        while i < chars.count {
            guard isDigit(chars[i]) else { i += 1; continue }
            var j = i + 1
            while j < chars.count {
                if isDigit(chars[j]) {
                    j += 1
                } else if chars[j] == "." || chars[j] == ":", j + 1 < chars.count, isDigit(chars[j + 1]) {
                    j += 1
                } else {
                    break
                }
            }
            found.append(String(chars[i..<j]))
            i = j
        }
        return found
    }

    /// Numbers written as English words ("six", "twenty", "second",
    /// "twice"), sorted. A
    /// rewrite that spells out a number, or adds one in words, changes
    /// what the line says.
    static func numberWords(in text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: { !$0.isLetter })
            .map(String.init)
            .filter { cardinalWords.contains($0) }
            .sorted()
    }

    private static func isDigit(_ character: Character) -> Bool {
        character.isASCII && character.isNumber
    }

    private static let cardinalWords: Set<String> = [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
        "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen",
        "seventeen", "eighteen", "nineteen", "twenty", "thirty", "forty", "fifty",
        "sixty", "seventy", "eighty", "ninety", "hundred", "thousand", "dozen",
        "first", "second", "third", "fourth", "fifth", "twice", "double", "triple", "half",
    ]
}

private extension RunVerdict {
    /// Words that would say something else than the verdict does. English:
    /// the model isn't asked in a language this can't check.
    var contradictions: [String] {
        let praise = ["perfect", "spot on", "on plan", "on target", "nailed", "well done", "great", "excellent",
                      "as planned", "as asked", "just right"]
        let fast = ["too fast", "too hard", "slow down"]
        let slow = ["too slow", "speed up", "go faster", "pick up the pace"]
        let short = ["cut short", "too short", "not enough", "missed", "fell short"]
        let long = ["too long", "too far"]
        return switch self {
        case .onPlan: fast + slow + short + long
        case .tooFast, .easyTooHard: praise + slow + short
        case .tooSlow: praise + fast + short
        case .cutShort: praise + long
        case .wentLong: praise + short
        case .unplanned: short + ["on plan", "as planned", "as asked"]
        }
    }
}
