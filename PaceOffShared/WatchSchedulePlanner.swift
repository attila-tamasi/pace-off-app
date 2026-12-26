// WatchSchedulePlanner.swift
// Which of the plan's runs go to Apple Watch, and as what: the next seven
// days' runs, today's as the day's prescription has it (readiness and the
// single-run cap included), later days as the plan wrote them. Rest days,
// strength-only days and the race stay off the watch. Pure: the WorkoutKit
// side (`WatchWorkoutScheduler`) only translates the result.

import Foundation

public struct ScheduledRun: Equatable, Sendable {
    /// The start of the run's day.
    public let day: Date
    /// "Threshold · 9 km", the name the watch shows.
    public let displayName: String
    public let blocks: WorkoutBlocks

    public init(day: Date, displayName: String, blocks: WorkoutBlocks) {
        self.day = day
        self.displayName = displayName
        self.blocks = blocks
    }
}

public enum WatchSchedulePlanner {

    /// Today and the six days after it.
    public static let days = 7

    /// The runs to schedule from `today` on, at most `limit` of them.
    ///
    /// - Parameter prescription: today's `DayPrescription`; when it comes
    ///   from the plan, today's entry is its run. Nil uses the plan as written.
    public static func runs(plan: TrainingPlan, today: Date, prescription: DayPrescription?,
                            limit: Int, calendar: Calendar = .current) -> [ScheduledRun] {
        guard limit > 0 else { return [] }
        let start = calendar.startOfDay(for: today)
        var result: [ScheduledRun] = []
        for offset in 0..<days {
            guard result.count < limit,
                  let day = calendar.date(byAdding: .day, value: offset, to: start),
                  // Midday, so the plan's own calendar lands on the same day.
                  let midday = calendar.date(byAdding: .hour, value: 12, to: day)
            else { continue }
            if offset == 0, let prescription, prescription.source == .plan, prescription.runWorkout == nil,
               let seconds = prescription.durationSeconds, let meters = prescription.distanceMeters {
                result.append(ScheduledRun(
                    day: day,
                    displayName: "\(WorkoutKind.easy.displayName) · \(Int((seconds / 60).rounded())) min",
                    blocks: .easy(seconds: seconds, estimatedMeters: meters)))
                continue
            }
            let workout: Workout?
            var easyPace = DayPrescription.easyPaceBand(in: plan, today: midday)
            if offset == 0, let prescription, prescription.source == .plan {
                workout = prescription.runWorkout
                easyPace = prescription.easyPaceBand(in: plan, today: midday)
            } else {
                workout = plan.todayDay(today: midday)?.workout
            }
            guard let workout,
                  let blocks = WorkoutBlocks.make(workout, goal: plan.goal, tier: plan.tier,
                                                  easyPace: easyPace)
            else { continue }
            result.append(ScheduledRun(day: day, displayName: displayName(workout), blocks: blocks))
        }
        return result
    }

    /// "Threshold · 9 km", "Long · 18.5 km", "Run and walk · 29 min".
    public static func displayName(_ workout: Workout) -> String {
        if let session = workout.runWalk {
            return "\(workout.kind.displayName) · \(Int((Double(session.totalSeconds) / 60).rounded())) min"
        }
        return "\(workout.kind.displayName) · \(DayPrescription.formatKm(workout.distanceKm)) km"
    }
}
