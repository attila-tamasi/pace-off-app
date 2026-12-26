// AppGroup.swift
// Shared app group identifier for sharing state between iOS app, Watch app, and widget.

import Foundation

public enum AppGroup {
    /// Must match the App Group entitlement on the iOS app, Watch app, and widget targets.
    public static let identifier = "group.com.paceoff.app"

    public static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: identifier)
    }

    public enum Keys {
        public static let lastTodayTarget = "paceoff.lastTodayTarget"
        public static let lastTodayVoiceLine = "paceoff.lastTodayVoiceLine"
        public static let runCompletedToday = "paceoff.runCompletedToday"
        public static let authComplete = "paceoff.authComplete"
        public static let onboardingComplete = "paceoff.onboardingComplete"
        public static let preferredVoiceTone = "paceoff.preferredVoiceTone"
        public static let notificationMorningHour = "paceoff.notif.morning"
        public static let notificationAfternoonHour = "paceoff.notif.afternoon"
        public static let notificationEveningHour = "paceoff.notif.evening"
        /// The daily pushes' on/off switch. Unset reads as on
        /// (`DailyPushPlanner.pushesEnabled`).
        public static let notificationsEnabled = "paceoff.notif.enabled"
        public static let userProfile = "paceoff.userProfile"
        public static let lastPlanWorkoutSummary = "paceoff.lastPlanWorkoutSummary"
        public static let planWorkoutCompletedToday = "paceoff.planWorkoutCompletedToday"
        /// Today's strength session for the widget ("Kettlebell · 35 min").
        public static let lastPlanStrengthSummary = "paceoff.lastPlanStrengthSummary"
        /// Whether a strength workout in Health covered today's session.
        public static let strengthCompletedToday = "paceoff.strengthCompletedToday"
        /// The day's prescribed distance in km (`DayPrescription`), absent
        /// on a rest day or when no prescription was written.
        public static let lastDayDistanceKm = "paceoff.lastDayDistanceKm"
        /// Today's readiness level and sentence, for Siri and Shortcuts.
        public static let lastReadinessLevel = "paceoff.lastReadinessLevel"
        public static let lastReadinessSentence = "paceoff.lastReadinessSentence"
        /// The Plan tab's "Send workouts to Apple Watch" switch.
        public static let sendWorkoutsToWatch = "paceoff.watch.sendWorkouts"
        /// The best efforts kept across runs (`BestEffortLog`, JSON).
        public static let bestEfforts = "paceoff.bestEfforts"
        /// Today's answer to "How do you feel?" (`CheckIn`, JSON).
        public static let checkIn = "paceoff.checkIn"
        /// When the runner chose today's ten easy minutes (`MinimumDay`).
        public static let minimumDay = "paceoff.minimumDay"
        /// The day's run in minutes, set only when it's asked for by time.
        public static let lastDayMinutes = "paceoff.lastDayMinutes"
        /// Kilometres or miles (`DistanceUnit`); unset follows the locale.
        public static let distanceUnit = "paceoff.distanceUnit"
        /// Whom the VO₂ max range compares with (`ReferenceSex`), picked by
        /// the runner when Health holds no sex.
        public static let vo2ReferenceSex = "paceoff.vo2ReferenceSex"
        /// Set once a Health read has held a run. A runner back after more
        /// than the 90-day window gets a restart target, not the first-run
        /// card a new runner gets.
        public static let hasSeenRun = "paceoff.hasSeenRun"
        /// The Profile switch "Weather-aware advice", off until turned on.
        public static let weatherAdvice = "paceoff.weatherAdvice"
        /// The Profile switch "Notes in Apple Intelligence's words", on until
        /// turned off (`CoachNarrator`).
        public static let rewordsNotes = "paceoff.rewordsNotes"
        /// The heat today's paces were last eased for (`HeatEasing`).
        public static let heatShown = "paceoff.heatShown"
        /// On the watch: the day the iPhone last sent (`WatchDay`, JSON) and
        /// the last run recorded there (`RunRecord`, JSON).
        public static let watchDay = "paceoff.watch.day"
        public static let watchLastRun = "paceoff.watch.lastRun"
    }

    /// Filename of the profile photo JPEG, stored in the App Group container
    /// (not UserDefaults — binary blobs don't belong there).
    public static let profilePhotoFilename = "profile-photo.jpg"

    /// Every App Group defaults key Pace Off writes starts with this.
    public static let keyPrefix = "paceoff."

    /// Filename of the active training plan's JSON in the container.
    public static let trainingPlanFilename = "training-plan.json"

    /// Whether a runner is set up (onboarding done). Nothing about a runner
    /// is computed, cached or shown before, or after they delete their data.
    public static var isRunnerSetUp: Bool {
        sharedDefaults?.bool(forKey: Keys.onboardingComplete) == true
    }

    /// The files Pace Off writes in the container: the active plan, the
    /// Health snapshot, the run ledger, the forecast with its place, and the
    /// profile photo.
    public static let containerFiles = [trainingPlanFilename, HealthDataCache.filename, RunLedger.filename,
                                        RunWeatherCache.filename, profilePhotoFilename]

    /// Erases everything Pace Off keeps in the App Group, for "Delete my
    /// data" and sign-out: every `keyPrefix` defaults key (profile, flags,
    /// settings, the widget's day) and every file in `containerFiles`.
    /// Apple Health keeps its data; only Pace Off's copy goes.
    public static func eraseAll(defaults: UserDefaults?,
                                containerURL: URL?,
                                fileManager: FileManager = .default) {
        if let defaults {
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix(keyPrefix) {
                defaults.removeObject(forKey: key)
            }
        }
        if let containerURL {
            for name in containerFiles {
                try? fileManager.removeItem(at: containerURL.appendingPathComponent(name))
            }
        }
    }

    /// URL of the shared App Group container directory, if available.
    public static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }
}
