// PreviewSupport.swift
// Sample data + lightweight wiring for SwiftUI #Preview blocks. Lives only
// in DEBUG builds; never shipped.

#if DEBUG
import SwiftUI
import UIKit

// MARK: - Sample profile

extension UserProfile {
    /// A fully-set-up profile used as the default in previews.
    static var sample: UserProfile {
        UserProfile(
            displayName: "Alex Runner",
            birthday: Calendar.current.date(from: DateComponents(year: 1992, month: 4, day: 17)),
            goal: .halfMarathon,
            personalBest: PersonalBest(durationSeconds: 5_482, year: 2024, distance: .halfMarathon),
            appleUserID: "preview-user.000123",
            hasPhoto: false
        )
    }

    /// A blank profile, for views that render the "not yet set up" path.
    static var empty: UserProfile { UserProfile() }
}

// MARK: - Sample runs

extension RunWindow {
    static var sample: RunWindow {
        let start = Calendar.current.startOfDay(for: Date()).addingTimeInterval(8 * 3_600)
        return RunWindow(start: start, end: start.addingTimeInterval(3_600), isClear: true, goByEffort: false,
                         feelsLikeC: 12, isDark: false,
                         reason: "Dry and 12 °C 08:00–09:00; rain from 16:00")
    }
}

extension CoachNote {
    static var sample: CoachNote {
        CoachNote(verdict: .tooFast, headline: RunVerdict.tooFast.label,
                  body: "5:00/km on an easy run set at 5:25–5:45/km. Easy runs only work when they're easy. Save the speed for the hard sessions.",
                  tip: "Next time, start slower than feels right and check your watch early.")
    }

    static var sampleReworded: CoachNote {
        sample.reworded(by: Rewording(
            of: sample,
            body: "You ran 5:00/km when the easy band was 5:25–5:45/km. Easy only helps if it stays easy, so keep that speed for hard days.",
            tip: "Hold back early next time, and let the watch keep you honest."))
    }
}

extension RunRecord {
    /// A single representative 8 km run with full running-dynamics data.
    static var sample: RunRecord {
        let now = Date()
        return RunRecord(
            startDate: Calendar.current.date(byAdding: .hour, value: -2, to: now) ?? now,
            endDate: Calendar.current.date(byAdding: .minute, value: -75, to: now) ?? now,
            distanceMeters: 8_120,
            durationSeconds: 45 * 60 + 22,
            activeEnergyKcal: 612,
            averageHeartRate: 154,
            averagePace: 335,
            averagePowerWatts: 248,
            averageStrideLengthMeters: 1.24,
            averageVerticalOscillationCm: 8.2,
            averageGroundContactMs: 232,
            averageCadenceSpm: 174,
            targetDistanceMeters: 8_000,
            hitTarget: true
        )
    }

    /// ~12 weeks of varied runs — enough to populate History grouping and
    /// the weekly-distance / pace charts in Trends.
    static var samples: [RunRecord] {
        let cal = Calendar.current
        let today = Date()
        let plan: [(daysAgo: Int, km: Double, paceSec: Double)] = [
            (1, 8.1, 335), (3, 5.2, 348), (6, 12.4, 352), (8, 4.0, 342),
            (10, 6.6, 339), (13, 10.0, 346), (15, 3.5, 358), (18, 7.8, 331),
            (21, 5.0, 350), (24, 9.4, 344), (28, 6.0, 336), (32, 11.0, 349),
            (35, 4.4, 340), (38, 8.6, 337), (42, 5.5, 351), (47, 7.0, 333),
            (52, 9.0, 345), (58, 6.5, 339), (63, 10.2, 348), (70, 7.5, 336),
            (78, 5.8, 354), (84, 8.8, 341)
        ]
        return plan.map { entry in
            let start = cal.date(byAdding: .day, value: -entry.daysAgo, to: today) ?? today
            let duration = entry.paceSec * entry.km
            return RunRecord(
                startDate: start,
                endDate: start.addingTimeInterval(duration),
                distanceMeters: entry.km * 1000,
                durationSeconds: duration,
                activeEnergyKcal: entry.km * 72,
                averageHeartRate: 148 + Double(entry.daysAgo % 7),
                averagePace: entry.paceSec,
                averagePowerWatts: 240 + Double(entry.daysAgo % 12),
                averageStrideLengthMeters: 1.22,
                averageVerticalOscillationCm: 8.4,
                averageGroundContactMs: 234,
                averageCadenceSpm: 172,
                targetDistanceMeters: entry.km * 1000,
                hitTarget: entry.km >= 5
            )
        }
    }
}

// MARK: - Sample target

extension RunTarget {
    /// A typical "firm" push: 8 km, slight downward VO₂ slope.
    static var sample: RunTarget {
        RunTarget(
            distanceMeters: 7_700,
            tone: .firm,
            daysSinceLastRun: 1,
            vo2MaxSlope: -0.05,
            baselineMeters: 7_200,
            ceilingClamped: false,
            fatigueGuardActive: false,
            computedAt: Date()
        )
    }
}

extension RunTarget {
    /// The short restart run after three weeks off.
    static var sampleRestart: RunTarget {
        RunTarget(
            distanceMeters: 3_000,
            tone: .restart,
            daysSinceLastRun: 23,
            vo2MaxSlope: nil,
            baselineMeters: 3_000,
            ceilingClamped: false,
            fatigueGuardActive: false,
            computedAt: Date()
        )
    }
}

// MARK: - Sample readiness

extension DailyReadiness {
    /// A green day, as after weeks of rest.
    static var sampleGreen: DailyReadiness {
        DailyReadiness(level: .green, sentence: "Recovery is on baseline. You're clear to push.",
                       hrvMs: 63, hrvBaselineMs: 62, restingHR: 51, restingHRBaseline: 51, computedAt: Date())
    }

    /// A yellow "ease off" day — HRV dipped below baseline overnight.
    static var sample: DailyReadiness {
        DailyReadiness(
            level: .yellow,
            sentence: "HRV is below your baseline, so make it an easy day.",
            hrvMs: 54,
            hrvBaselineMs: 63,
            restingHR: 52,
            restingHRBaseline: 51,
            computedAt: Date()
        )
    }

    /// A red rest day — both signals off baseline.
    static var sampleRed: DailyReadiness {
        DailyReadiness(
            level: .red,
            sentence: "HRV down and resting heart rate up. Your body is asking for rest.",
            hrvMs: 44,
            hrvBaselineMs: 63,
            restingHR: 56,
            restingHRBaseline: 51,
            computedAt: Date()
        )
    }
}

// MARK: - Sample VO₂ max series

extension VO2MaxSnapshot {
    /// A year of weekly readings drifting between 46 and 52, used by the
    /// VO₂ Max detail screen and the Trends chart.
    static var samples: [VO2MaxSnapshot] {
        let cal = Calendar.current
        let today = Date()
        return (0..<52).map { weeksAgo in
            let date = cal.date(byAdding: .weekOfYear, value: -weeksAgo, to: today) ?? today
            let trend = 48.0 + sin(Double(weeksAgo) / 6.0) * 2.4 - Double(weeksAgo) * 0.03
            return VO2MaxSnapshot(date: date, value: trend)
        }
        .reversed()
    }
}

extension VO2MaxSnapshot {
    /// A runner who peaked in early autumn, then ran less and less: 38
    /// down to 30.6, the last reading four weeks old.
    static var samplesFalling: [VO2MaxSnapshot] {
        [(330, 34.0), (300, 34.8), (270, 35.6), (240, 36.1), (210, 36.8), (180, 37.4), (150, 37.9), (120, 38.2),
         (110, 38.0), (95, 36.9), (80, 35.2), (66, 33.6), (52, 32.1), (40, 31.4), (34, 30.9), (28, 30.6)]
            .map { VO2MaxSnapshot(date: Date(timeIntervalSinceNow: -Double($0.0) * 86_400), value: $0.1) }
    }
}

extension RunRecord {
    /// 5 km runs over the last 90 days, one every `days`, the newest
    /// `from` days ago.
    static func samplesEvery(_ days: Int, from: Int) -> [RunRecord] {
        stride(from: from, to: 90, by: days).map {
            let start = Date(timeIntervalSinceNow: -Double($0) * 86_400)
            return RunRecord(startDate: start, endDate: start.addingTimeInterval(1_800),
                             distanceMeters: 5_000, durationSeconds: 1_800)
        }
    }
}

// MARK: - Preview ProfileStore

@MainActor
enum PreviewProfileStore {
    /// A populated store, used by views that render the runner's identity.
    static var populated: ProfileStore {
        let store = ProfileStore()
        store.previewLoad(profile: .sample, photo: nil)
        return store
    }

    /// An empty store, used by views that render the "needs setup" path.
    static var empty: ProfileStore {
        let store = ProfileStore()
        store.previewLoad(profile: nil, photo: nil)
        return store
    }

    /// Marathon goal with a race day 14 weeks out. Used by the training-plan
    /// picker preview to exercise the race-date code path.
    static var marathonWithRaceDay: ProfileStore {
        var profile = UserProfile.sample
        profile.goal = .marathon
        profile.goalDate = Calendar.current.date(byAdding: .weekOfYear, value: 14, to: Date())
        profile.personalBest = PersonalBest(durationSeconds: 14_400, year: 2024, distance: .marathon) // 4:00:00
        let store = ProfileStore()
        store.previewLoad(profile: profile, photo: nil)
        return store
    }
}

// MARK: - Preview AppleSignInService

@MainActor
enum PreviewAppleSignInService {
    static var signedIn: AppleSignInService {
        let svc = AppleSignInService.shared
        svc.previewSetState(.signedIn)
        return svc
    }

    static var notSignedIn: AppleSignInService {
        let svc = AppleSignInService.shared
        svc.previewSetState(.notSignedIn)
        return svc
    }
}

// MARK: - Sample statistics

extension StatisticsStore {
    /// Two and a half years of a runner building up, three to four runs a
    /// week, with the Health readings of a watch worn day and night.
    static var preview: StatisticsStore {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        func morning(_ daysAgo: Int) -> Date {
            cal.date(byAdding: .hour, value: 7, to: cal.date(byAdding: .day, value: -daysAgo, to: today)!)!
        }
        var runs: [RunRecord] = []
        for daysAgo in 1...900 where [0, 2, 4].contains(daysAgo % 7) || daysAgo % 13 == 0 {
            let form = 1 - Double(daysAgo) / 900
            let wobble = sin(Double(daysAgo) * 1.7)
            let km = (daysAgo % 7 == 0 ? 11.0 : 5.5) * (0.8 + 0.5 * form) + wobble
            let pace = 385 - 55 * form + 12 * wobble
            runs.append(RunRecord(startDate: morning(daysAgo), endDate: morning(daysAgo).addingTimeInterval(pace * km),
                                  distanceMeters: km * 1000, durationSeconds: pace * km,
                                  activeEnergyKcal: km * 72,
                                  averageHeartRate: 156 - 8 * form + 5 * wobble, averagePace: pace,
                                  averageCadenceSpm: 164 + 8 * form + 2 * wobble))
        }
        let days = Array((0..<900).reversed())
        return StatisticsStore(
            runs: runs.sorted { $0.startDate < $1.startDate },
            vo2Max: days.filter { $0 % 5 == 0 }.map {
                VO2MaxSnapshot(date: morning($0), value: 49 - 7 * Double($0) / 900 + 0.4 * sin(Double($0)))
            },
            restingHeartRate: days.map {
                RestingHeartRateSnapshot(date: morning($0), bpm: 50 + 7 * Double($0) / 900 + 1.5 * sin(Double($0) / 3))
            },
            hrv: days.map {
                HRVSnapshot(date: morning($0), sdnnMs: 64 - 14 * Double($0) / 900 + 7 * sin(Double($0) / 2.3))
            }
        )
    }
}
#endif
