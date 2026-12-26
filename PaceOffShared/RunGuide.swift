// RunGuide.swift
// Where a runner is in today's run, from the distance (or, on a run asked
// for by time, the time) so far: the step
// they're on, what's left of it, and whether their pace fits its band. The
// watch shows this and taps the wrist when a step changes. Pure and
// Sendable.

import Foundation

public struct RunGuide: Equatable, Sendable {

    /// The run's steps in order. Empty for a run without a goal.
    public let steps: [WorkoutStep]

    public init(steps: [WorkoutStep]) {
        self.steps = steps.filter { $0.distanceMeters > 0 }
    }

    /// The day's plan steps, else its distance as one step at its pace.
    /// No steps on a rest day or without a day: the runner runs free.
    public init(day: WatchDay?) {
        if let blocks = day?.blocks {
            self.init(steps: blocks.flattened)
        } else if let day, let distance = day.distanceMeters {
            self.init(steps: [WorkoutStep(purpose: .work, distanceMeters: distance,
                                          paceMinSecPerKm: day.paceMinSecPerKm,
                                          paceMaxSecPerKm: day.paceMaxSecPerKm,
                                          durationSeconds: day.durationSeconds)])
        } else {
            self.init(steps: [])
        }
    }

    public var totalMeters: Double { steps.reduce(0) { $0 + $1.distanceMeters } }

    public enum Position: Equatable, Sendable {
        /// A run without a goal.
        case free
        /// On step `index`, with `remainingMeters` of it to go.
        case step(index: Int, remainingMeters: Double)
        /// On a run by time, with `remainingSeconds` to go.
        case timed(remainingSeconds: Double)
        /// On step `index` of a run whose steps end by time.
        case timedStep(index: Int, remainingSeconds: Double)
        /// Past the last step.
        case complete
    }

    /// The run's time, when it's a single step that ends by time.
    public var goalSeconds: Double? { steps.count == 1 ? steps[0].durationSeconds : nil }

    /// The run counts time and not distance: every step ends by time.
    public var isTimed: Bool { !steps.isEmpty && steps.allSatisfy { $0.durationSeconds != nil } }

    /// `seconds` is the running time so far, which only a run by time reads.
    public func position(atMeters meters: Double, seconds: Double = 0) -> Position {
        guard !steps.isEmpty else { return .free }
        if let goalSeconds {
            return seconds < goalSeconds ? .timed(remainingSeconds: goalSeconds - max(0, seconds)) : .complete
        }
        var end = 0.0
        if isTimed {
            for (index, step) in steps.enumerated() {
                end += step.durationSeconds ?? 0
                if seconds < end { return .timedStep(index: index, remainingSeconds: end - max(0, seconds)) }
            }
            return .complete
        }
        for (index, step) in steps.enumerated() {
            end += step.distanceMeters
            if meters < end { return .step(index: index, remainingMeters: end - max(0, meters)) }
        }
        return .complete
    }

    /// Which rep step `index` is and out of how many. Nil when the run has
    /// a single work step, or the step isn't work.
    public func rep(at index: Int) -> (number: Int, count: Int)? {
        guard steps.indices.contains(index), steps[index].purpose == .work else { return nil }
        let count = steps.filter { $0.purpose == .work }.count
        guard count > 1 else { return nil }
        return (steps[...index].filter { $0.purpose == .work }.count, count)
    }

    // MARK: - Pace

    public enum PaceVerdict: Equatable, Sendable {
        case tooFast
        case onPace
        case tooSlow
    }

    /// Seconds per km a pace may sit outside the band before it's called
    /// out: GPS pace isn't better than that over half a minute.
    public static let paceTolerance = 5.0

    /// Nil when there's no pace yet or the step has no band.
    public static func verdict(secondsPerKm pace: Double?, for step: WorkoutStep) -> PaceVerdict? {
        guard let pace, let fast = step.paceMinSecPerKm, let slow = step.paceMaxSecPerKm else { return nil }
        if pace < fast - paceTolerance { return .tooFast }
        if pace > slow + paceTolerance { return .tooSlow }
        return .onPace
    }
}

/// The pace over the last half minute, from the distance as it grows. The
/// average since the start says little about the pace now, and a single
/// reading jumps about.
public struct RollingPace: Equatable, Sendable {

    private struct Sample: Equatable, Sendable {
        let time: TimeInterval
        let meters: Double
    }

    /// The stretch the pace is taken over, in seconds.
    public static let window: TimeInterval = 30
    /// Less than this and there's no pace yet.
    static let minimumSpan: TimeInterval = 10
    static let minimumMeters = 15.0
    /// Without a new reading for this long the runner has stopped, or the
    /// signal has: no pace.
    static let staleAfter: TimeInterval = 15

    private var samples: [Sample] = []

    public init() {}

    /// Adds the distance run so far at `time` (elapsed seconds, pauses
    /// left out).
    public mutating func add(meters: Double, at time: TimeInterval) {
        if let last = samples.last, time <= last.time || meters < last.meters { return }
        samples.append(Sample(time: time, meters: meters))
        // Keep one sample from before the window, so it stays covered.
        while samples.count > 2, samples[1].time <= time - Self.window { samples.removeFirst() }
    }

    /// Forgets the past, as after a pause.
    public mutating func reset() { samples = [] }

    /// Seconds per km at `time`, nil without enough recent distance.
    public func secondsPerKm(at time: TimeInterval) -> Double? {
        guard let first = samples.first, let last = samples.last,
              time - last.time <= Self.staleAfter,
              last.time - first.time >= Self.minimumSpan,
              last.meters - first.meters >= Self.minimumMeters else { return nil }
        return (last.time - first.time) / ((last.meters - first.meters) / 1_000)
    }
}
