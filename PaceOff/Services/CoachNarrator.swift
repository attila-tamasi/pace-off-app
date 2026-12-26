// CoachNarrator.swift
// Has the on-device Apple Intelligence model reword a coach's note. It gets
// the finished note and gives back other words for its body and tip; the
// verdict, the headline and every number stay the app's, and a wording that
// `NarrationCheck` doesn't accept is thrown away. Nothing leaves the phone.
//
// Foreground only: the system rate-limits the model in the background.
// Works for any `CoachNote`, not only a run's.

import Foundation
import os

#if canImport(FoundationModels)
import FoundationModels
#endif

@MainActor
public final class CoachNarrator {

    public static let shared = CoachNarrator()

    /// The template is on screen meanwhile, so this can take its time.
    private static let timeoutSeconds = 12.0

    private let log = Logger(subsystem: "com.paceoff.app", category: "CoachNarrator")

    private init() {}

    /// Profile's switch, on until turned off.
    public var isOn: Bool {
        (AppGroup.sharedDefaults?.object(forKey: AppGroup.Keys.rewordsNotes) as? Bool) ?? true
    }

    /// Whether this phone can reword notes now. English only: the check
    /// that a wording keeps the verdict reads English.
    public var isAvailable: Bool {
        #if canImport(FoundationModels)
        guard Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true else { return false }
        return SystemLanguageModel.default.isAvailable
        #else
        return false
        #endif
    }

    /// Loads the model ahead of a note about to need it.
    public func prewarm() {
        #if canImport(FoundationModels)
        guard isOn, isAvailable else { return }
        LanguageModelSession(instructions: Self.instructions).prewarm()
        #endif
    }

    /// Other words for `note`, or nil: the model is off, missing, slow, or
    /// its words didn't pass.
    public func reword(_ note: CoachNote) async -> CoachNote.Rewording? {
        #if canImport(FoundationModels)
        guard isOn, isAvailable else { return nil }
        let instructions = Self.instructions
        let prompt = """
            Verdict: \(note.headline)
            Body: \(note.body)
            Tip: \(note.tip)
            """
        do {
            let draft = try await withThrowingTaskGroup(of: CoachNoteDraft?.self) { group in
                group.addTask {
                    let session = LanguageModelSession(instructions: instructions)
                    return try await session.respond(to: prompt, generating: CoachNoteDraft.self).content
                }
                group.addTask {
                    try await Task.sleep(nanoseconds: UInt64(Self.timeoutSeconds * 1_000_000_000))
                    return nil
                }
                let first = try await group.next()
                group.cancelAll()
                return first ?? nil
            }
            guard let draft else { return nil }
            let body = draft.body.trimmingCharacters(in: .whitespacesAndNewlines)
            let tip = draft.tip.trimmingCharacters(in: .whitespacesAndNewlines)
            guard NarrationCheck.accepts(body: body, tip: tip, for: note) else {
                log.info("A rewording was turned away")
                return nil
            }
            return CoachNote.Rewording(of: note, body: body, tip: tip)
        } catch {
            log.error("Rewording failed: \(String(describing: error), privacy: .public)")
            return nil
        }
        #else
        return nil
        #endif
    }

    private static let instructions = """
        You are the coach in Pace Off, a running app: direct, a little blunt, on the runner's side, never cruel.
        You get a finished note about a run. Say the same in fresh words, talking to the runner as "you".
        Rules:
        - Keep the verdict and the meaning of every sentence. Add no facts, no praise and no blame that isn't there.
        - Keep every number exactly as written, in digits, with its unit, in the same order. Add no other numbers, not even as words.
        - Say nothing about injury, illness or treatment that the note doesn't say.
        - The body is as long as the original or shorter. The tip is a single sentence or two short ones.
        - No emoji, no exclamation points, no dashes between clauses.
        """
}

#if canImport(FoundationModels)
@Generable(description: "A coach's note about a run, in fresh words")
struct CoachNoteDraft: Sendable {
    @Guide(description: "The body in fresh words, with the same numbers in the same order")
    var body: String
    @Guide(description: "The tip in fresh words")
    var tip: String
}
#endif
