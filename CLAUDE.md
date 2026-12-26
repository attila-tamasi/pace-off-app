# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this app is
iOS + watchOS running app. Reads runs, VO₂ max, HR from Apple Health, computes a daily push target, prescribes multi-week Daniels-VDOT training plans, and projects race times. One-liner: **"The running buddy that knows when to push you and when you need rest."**

No accounts (Sign in with Apple is optional). No servers. Privacy label: *Data Not Collected*.

Companion docs: `ROADMAP.md` (the prioritised backlog: what to build next), `LOOP.md` (how Claude works through the roadmap on its own), `ARCHITECTURE.md` (where the app is going: the no-backend decision, the Apple Intelligence design, the building blocks to come), `docs/research-2026-11.md` (the competitor research behind both, in Hungarian), `SPEC.md` (shipped features + V2 proposals), `README.md` (build/run walkthrough), `Pace Off - PRD.docx` (full product spec — the PRD § references in code comments point here).

## Tech stack
- SwiftUI, Swift 6, iOS 26 / watchOS 26 minimum
- HealthKit for runs, VO₂ max, HR, running dynamics, sleep, dateOfBirth
- Modern Swift Observation framework (`@Observable`, `@Environment(Type.self)`) — **not** `ObservableObject`
- Swift Concurrency (async/await); no Combine unless unavoidable. `SWIFT_STRICT_CONCURRENCY` is currently `minimal` (MVP scaffold — to be tightened later).
- FoundationModels (Apple Intelligence, on-device) is used for optional voice-line rewrites — system framework, always behind `#if canImport` with a canned-copy fallback, in the foreground only, and a rewrite is shown only when `NarrationCheck` finds the canned line's numbers in it
- Copy is localizable: `PaceOff/Localizable.xcstrings` (app) and `PaceOffWidget/Localizable.xcstrings` (widget) are the String Catalogs, the key is the English text. A SwiftUI literal (`Text("…")`, `Button("…")`) reaches the catalog by itself; a helper that takes a label takes `LocalizedStringKey`, and text built in code (including `PaceOffShared`) uses `String(localized:)`. Dates and numbers are formatted by the locale. New copy ships in every language the app supports (English now; Hungarian with F-08b). No em dash in anything a runner reads: split the sentence or use a comma or colon, and a missing value shows as "--" (`CopyStyleTests` checks the sources). CI's "Export localizable strings" step lists every string the compiler found
- Persistence: App Group `UserDefaults` + small JSON files in the App Group container. **No SwiftData, no CoreData, no CloudKit, no third-party backend.**
- XcodeGen (`project.yml`) generates `PaceOff.xcodeproj` — regenerate after changing targets: `xcodegen generate`
- No third-party Swift packages in V1 unless explicitly agreed

## Targets & layout
Five targets defined in `project.yml`:
- `PaceOff` — iPhone app (sources: `PaceOff/`)
- `PaceOff Watch App` — watchOS companion (sources: `PaceOffWatch Watch App/` — note the folder name differs from the target name)
- `PaceOffWidget` — Lock Screen / Home Screen widget (draws the day the app caches through `WidgetCache` in App Group `UserDefaults`; a day cached on an earlier date shows as "Open Pace Off") and the Control Center control (`TodayControl`, running `OpenTodayIntent`, which both targets build). Siri and Shortcuts (`PaceOff/PaceOffIntents.swift`) answer from the same cached day through `SiriAnswer`, with no HealthKit
- `PaceOffWatchWidget` — watch face complications and Smart Stack widget, drawn from the `WatchDay` the watch app keeps in the watch's App Group
- `PaceOffTests` — XCTest suite (`PushTargetEngineTests`, `TrainingPlanGeneratorTests`, `TrainingPlanReconcilerTests`, `GoalPredictionServiceTests`, `HealthDataCacheTests`, `ReadinessEngineTests`, `DailyPushPlannerTests`, `VoiceCopyTests`, `WidgetCacheTests`, `HeartTrendTests`, `WorkoutProfileTests`, `WeekReviewTests`, `RunWindowPlannerTests`, `NarrationCheckTests`, `DayPrescriptionTests`, `SingleRunCapTests`, `WorkoutBlocksTests`, `WatchSchedulePlannerTests`, `BestEffortsTests`, `BestEffortLogTests`, `PaceSourceTests`, `SleepReadinessTests`, `RunLedgerTests`, `CheckInTests`, `HeartRateZonesTests`, `SiriAnswerTests`, `DistanceUnitsTests`, `RunStatisticsTests`, `WatchDayTests`, `RunGuideTests`, `VO2MaxStandingTests`, `VO2MaxForecastTests`, `TrainingBreakTests`, `MinimumDayTests`, `RunWalkTests`, `RunForecastTests`, `CopyStyleTests`, and others); unit tests are cheap and expected

`PaceOffShared/` is **not a target** — it's a source folder compiled directly into every target above. Keep it free of UIKit, and free of HealthKit where avoidable, so it stays testable.

All targets read/write shared state through the `group.com.paceoff.app` App Group. It doesn't sync between iPhone and watch: what the watch shows is sent by `WatchDaySender`. Keys and the container URL live in `PaceOffShared/AppGroup.swift`. JSON files in the container: `training-plan.json` (active plan), `health-cache.json` (Health snapshot), `run-ledger.json` (`RunLedger`: each day's prescription as shown and the day each run belongs to), `run-weather.json` (`RunWeatherCache`: the last approximate place and its forecast), `profile-photo.jpg`. All of them are in `AppGroup.containerFiles`, which Delete My Data and sign-out erase.

The app icon is one opaque 1024×1024 PNG, the same file in the iOS, widget and watch `AppIcon.appiconset`s. iOS derives the dark and tinted appearances. Don't build an icon from SF Symbols: their licence rules them out of app icons.

## Design rules
- iOS 26 **Liquid Glass** design language: prefer native materials (`.glassEffect`, `.background`, system backgrounds); never fake glass with manual blur/opacity hacks
- Screens read like Apple's Health app: large titles, data in `MetricCard`s (solid `secondarySystemGroupedBackground` cards with a coloured symbol + category, a big value, an optional mini chart). Glass stays on the navigation layer (tab bar, toolbar, pills), as in Health. Colour by meaning: the icon's blue (accent) for fitness and the plan, the track orange for running, pink for heart data
- Follow Apple HIG: SF Symbols only, Dynamic Type, system colors, standard navigation. A big custom size (hero numbers, artwork symbols) uses `.scaledFont(size:weight:design:)` from `Views/Design/ScaledFont.swift`, never a fixed `.font(.system(size:))`, so it follows the text-size setting; repeating or sliding animations respect `accessibilityReduceMotion`
- Support Dark Mode from day one; respect safe areas
- Minimal UI: one screen = one job. Don't stuff dashboards with stats.
- Accessibility: VoiceOver labels on interactive elements, sensible Dynamic Type behavior
- Brand colors/gradients are centralized in `PaceOff/Views/Design/`: `BrandPalette` (the icon's blues and track oranges, `BrandMark`), `TrackBend` (the icon's running track, drawn, plus the full-screen `BrandBackdrop`) and `BrandHero`. Reuse them, don't hardcode hex values in views. Small coloured text takes `BrandPalette`'s text colours (`trackText`, `goodText`, `cautionText`, `stopText`, `tealText`), which meet the contrast minimums; the bright ones are for fills and lines. Corner radii come from `CornerRadius`, no numbers in views

## Architecture
- Tabs: Today · History · Trends · Plan. Profile opens as a sheet from the avatar on Today, as in Health. The selected tab lives in `AppNavigation` (`@Observable`, in `RootView.swift`, injected with `.environment`), so a screen inside one tab can switch to another
- iPad focuses on statistics and records no runs (owner's decision, 2026-12-26); leaving the coaching out was a choice made while building it, which the owner may still change: `PadRootView` (`Views/Statistics/`) replaces the tabs above with Statistics and Runs, fed by `StatisticsStore`. No daily target, plan, pushes or background refresh there; `AppDevice.isStatisticsOnly` is the one place that decides it. Use it only for what the app does; lay screens out by window width and size class
- `PaceOffApp` owns the launch-flow state machine (`.splash → .auth → .onboarding → .main`, gated by `@AppStorage` flags in App Group defaults) and injects all services via `.environment(...)`
- Feature-based folder layout under `PaceOff/Views/` (one folder per screen or feature — e.g. `Views/Training/`, `Views/Onboarding/`, `Views/Legal/`, `Views/Design/`, `Views/Preview/`)
- Views stay dumb; `@MainActor @Observable` singletons own state and side effects:
  - `ProfileStore` — user identity, goal, PB, race date (single source of truth; the training-plan picker writes straight to it)
  - `TrainingPlanStore` — active plan, persisted as `training-plan.json`
  - `HealthKitService` — all HealthKit reads, background delivery via `HKObserverQuery`
  - `NotificationScheduler` — `UNUserNotificationCenter`, max three pushes/day, one-shot for today only, plus the away nudges after the last run (rules in `DailyPushPlanner`)
  - `NotificationActions` — the pushes' buttons: "Just 10 minutes" on the afternoon push saves the `MinimumDay` choice and opens Today
  - `BackgroundRefreshService` — `BGAppRefreshTask` (`com.paceoff.app.refresh`); registered in `PaceOffApp.init()` because iOS rejects registration after launch finishes. Each run re-syncs Health, recomputes the target, reconciles/retunes the training plan (`TrainingPlanReconciler`), and reschedules plan-aware notifications. A run whose Health read was kept out of the cache (locked phone, failed or empty read) changes nothing: no target, no retune, no rescheduled pushes.
  - `AppleSignInService`, `AppleIntelligenceCopy` (voice-line rewriter for the foreground refresh, nil-fallback to canned `VoiceCopy`; keeps accepted rewrites by their canned line)
  - `WatchWorkoutScheduler` — WorkoutKit: schedules the plan's next seven days of runs into Apple's Workout app on the watch, with pace alerts, behind the Plan tab's "Send workouts to Apple Watch" switch (App Group `sendWorkoutsToWatch`); every refresh and plan change schedules again, ending the plan or deleting the runner's data removes them
  - `BestEffortService` — after the foreground refresh, reads the routes of runs not yet looked at (12 per refresh, the last 90 days), keeps the bests (`BestEffortLog`), makes a faster one the PB for its distance and sends one notification for a best from the last three days (none on the first fill)
  - `RunWeatherService` — the only importer of WeatherKit, and the phone's location: behind Profile's "Weather-aware advice" switch, fetches the forecast when `RunWeatherCache` says so and has `NotificationScheduler.updateWeather` rewrite the scheduled morning pushes. Wherever the app shows weather, `WeatherSourcesLink` goes with it (Apple's terms)
  - `TodayViewModel` — state container for the Today screen
- Pure algorithms live in `PaceOffShared` — `Sendable`, no I/O, unit-tested: `PushTargetEngine` (daily target, PRD §7), `TrainingPlanGenerator` + `VDOTCalculator` (both in `TrainingPlanGenerator.swift`; Daniels' formula closed-form, no lookup tables), `GoalPredictionService`, `ReadinessEngine` (daily green/yellow/red traffic light from HRV, resting HR, last night's sleep (`SleepNight`: time asleep per night, noon to noon) and the runner's own morning answer (`CheckIn`: Fresh, Normal, Tired, Sore, Unwell, in App Group defaults for today only); its verdict feeds `PushTargetEngine` — red caps the day at 0.6× baseline, yellow holds baseline), `TrainingPlanReconciler` (today's plan-workout status + VDOT-drift pace retune for the background sync), `DailyPushPlanner` (which of the day's pushes go out, when, with what text), `HeartTrend` (the HRV and resting HR screens' daily values and baseline, on `ReadinessEngine`'s windows and thresholds), `WorkoutHeartRate` / `WorkoutElevation` (a run's heart rate over time and elevation gain, loss and profile, in `WorkoutProfile.swift`), `WeekReview` (the last seven days with each day's runs and plan workout, by `TrainingPlanReconciler`'s completion rule), `VoiceState` (which voice line a day gets; `VoiceCopy` holds the lines), `RunStreak` (consecutive running days, alive until the day is over) `BestEfforts` (a run's fastest 1 km, mile, 5 km, 10 km and half marathon from its GPS route, the end interpolated between points, GPS jumps left out; and the bests kept across runs), `BestEffortLog` (the bests kept and the runs already looked at, in App Group defaults; a new best's PB for its distance and its notification line), `PaceSource` (where a plan's paces come from: the higher of the last 90 days' 5 km / 10 km / half best efforts and Health's VO₂ max, else the PB, else the beginner default; the plan picker, the rebuild and the retune all resolve the VDOT here), `RunStatistics` (the iPad's numbers over 30 days, 3 months, a year or everything: totals against the same stretch before, distance buckets, trends, this year against last), `HeartRateZones` (five zones from max HR: the 90-day peak, else 208 − 0.7 × age; a run's time in each) and `EasyRunCheck` (a run meant easy, by the day's ledger row, with over 20% of its time above zone 2 gets a note), `DistanceUnit` / `UnitFormatter` (kilometres or miles, the locale's by default; the one formatter for distances, paces, speeds and whole units under a cap, with locale decimals: what a runner reads goes through it, the engines stay in metres), `WatchSchedulePlanner` (which runs go to Apple Watch: the next seven days', today's as the day's prescription has it, no rest, strength-only or race days), `WorkoutBlocks` (a plan workout as the steps a watch runs: warm-up, repeated work and recovery, cool-down, each with its distance and pace band; quality sessions follow their notes), `SingleRunCap` (no prescribed run longer than 110% of the longest of the previous 30 days; applied to the daily target in `PushTargetEngine.target` and to today's plan run in `DayPrescription`), `DayPrescription` (the one prescription for today: the plan's workout as readiness changes it, rest on a plan rest day or when the runner said they're unwell, the daily target without a plan workout), `NarrationCheck` (whether a model's rewording may replace a line: the same numbers, each as often, none added, within a length cap) `RunWalkPlanner` / `RunWalkSession` / `RunWalkProgress` (in `RunWalk.swift`: the Start running and Back to running plans, timed run and walk sessions in an ordinary `TrainingPlan`; `TrainingPlan.runWalk` says which week began on which day, a week ends with its third session, `advancingRunWalk` moves it on or back and only gets a fresh Health read, never a stale cache), `VO2MaxStanding` (the VO₂ max against the average range for the runner's age and sex, FRIEND registry 2015, ages 20 to 79; the sex comes from Health, else the runner's pick; `VO2MaxDrop`, the slip from their best month; `VO2MaxStep`, how to raise it), `VO2MaxForecast` (where VO₂ max may be in eight weeks with three runs a week and if nothing changes, as bands from published rates), `TrainingBreak` (a week or more without a run: the voice line, Today's warning card and the pushes say so, from two weeks the plan's run is cut to the restart distance, and nudges 7, 14, 21, 30 and 60 days after the last run are scheduled ahead, because iOS stops refreshing an app nobody opens), `MinimumDay` ("Not feeling it today": the runner's choice, for today only and in App Group defaults, to swap the day's run for ten easy minutes that count as done; `DayPrescription` applies it as a run by time, `durationSeconds`, so every surface shows minutes and not a distance) and `RunWindowPlanner` (when in the day to run, from an hourly forecast: rain, heat or cold, wind and darkness avoided in that order, with the morning push's reason line)
- `RunLedger` (also `PaceOffShared`, an actor like `HealthDataCache`) is Pace Off's memory of past days: a fresh sync (foreground or background) writes today's prescription as shown and files each new run under its day, by its Health workout UUID (`RunRecord.id`, the same on every read); a later refresh the same day replaces today's row, past days are never rewritten, rows over two years old are dropped. On the device only
- `HealthDataCache` (also `PaceOffShared`) is an **actor** that snapshots Health reads to `health-cache.json` so views render instantly on cold launch while a fresh sync runs. `HealthSyncDecision` (same file) decides whether a read may replace the snapshot: a locked or failed read never does, and an empty one only once the cache is over 3 days old
- HealthKit access is confined to `HealthKitService` (`@MainActor`) on iOS and `WorkoutSessionManager` on watchOS. Nothing else imports `HealthKit`.
- Watch app: the iPhone sends each refresh's `WatchDay` (`PaceOffShared`) through WatchConnectivity (`WatchDaySender` → `WatchDayReceiver`); `WorkoutSessionManager` drives `HKWorkoutSession` + `HKLiveWorkoutBuilder` and the GPS route; `RunGuide` (`PaceOffShared`) says which step the runner is on and whether the pace fits. The watch never computes a prescription. `SampleScreen` holds every screen with sample data, and `watch-screenshots.yml` photographs them on a PR
- Preview support in `Views/Preview/PreviewSupport.swift`: sample data + `PreviewProfileStore`, gated behind `#if DEBUG`
- A language model phrases, it never decides. Every number and verdict a runner sees comes from a pure function; the on-device model may only reword that text, in the foreground, and the canned or template text is the fallback and the product on phones and in languages the model doesn't cover (`ARCHITECTURE.md`, "Rules for every model feature")

## Working style
- Work feature-by-feature per `SPEC.md`; keep PRs small and compilable
- Propose a plan for anything non-trivial before touching code
- **Never** introduce CloudKit, SwiftData, or a third-party dependency without confirming — flag it, wait for a yes
- Match existing patterns before inventing new ones (e.g. new stores follow the `@Observable` + App Group `UserDefaults` / JSON-in-container pattern used by `ProfileStore`, `TrainingPlanStore`, `HealthDataCache`)
- Modern `#Preview` blocks use `.environment(...)` injection — not `.environmentObject` and not custom preview `ObservableObject` wrappers
- No comments narrating the current task or PR ("added for issue #123") — those belong in the PR description

## Build & test
```
xcodebuild build -scheme PaceOff -destination 'generic/platform=iOS Simulator'
```

Regenerate the project after editing `project.yml`: `xcodegen generate` (the generated `.xcodeproj` is committed).

Every push to `main` also runs `.github/workflows/testflight.yml`: a Release device build, then, once the App Store Connect key's secrets exist, an archive uploaded to TestFlight (README: TestFlight).

**Cloud sessions have no Xcode, XcodeGen or Swift toolchain.** GitHub Actions CI (`.github/workflows/ci.yml`: build + `PaceOffTests` on a macOS runner) is the compiler there, so re-read a diff for build errors before pushing; `LOOP.md` § 4 has the checklist. Add a new Swift file (or a `.xcstrings` catalog) to the project with `python3 scripts/pbxproj.py add <path> <target>…`, which makes the same edits XcodeGen would.

Do not run `xcodebuild test` in ad-hoc automation — it hangs on host device discovery in some environments. Run tests from Xcode (the `PaceOff` scheme's test action runs `PaceOffTests`). Test files compile `PaceOffShared` sources directly, so engine tests need no simulator-hosted app state.

## Scope discipline
The training-plan feature is **in scope** and shipping — a VDOT-based generator (`TrainingPlanGenerator`), a picker, a detail view, and a persistent active plan (`TrainingPlanStore`). Do not remove or gut it.

Anything that would require **CloudKit, a server, a paywall, Android, or a chat surface** is out of scope for the current milestone. `ROADMAP.md` tracks these under **Needs a decision** (D-08 to D-14), `ARCHITECTURE.md` says where each boundary runs, and `SPEC.md` keeps the older proposals under **V2+ / needs decision** — they are ideas, not commitments. Ask before starting one. Sending a runner's data to a third-party AI service belongs in the same list.

## Autonomous development
`ROADMAP.md` is the single queue of work, in priority order; `LOOP.md` is the procedure that takes its top item to a merged PR without the owner present. When running the loop:
- One roadmap item per PR, titled `[roadmap <ID>] …`, with the item's status updated in `ROADMAP.md` in the same PR.
- Never start an item with status `decision` or `blocked`; anything needing the owner's call becomes `blocked: <question>` rather than a guess.
- Items are merged by the loop only with green CI and a clean self-review. Since 2026-11-08 every item is `Merge: auto`: the owner doesn't approve PRs. A PR that touches entitlements, signing, privacy strings, legal or App Store copy, or removes a feature, says so in its title and the report.
- UI changes can't be seen from the cloud: list them in the roadmap's **Visual check queue**.
- A direct request from the owner always wins over the roadmap.

## Current priorities (2026-11)
- The goal: the number-one coach for runners with an iPhone and an Apple Watch. Pace Off owns the start of the day (what to run, and why) and the end (how it went, and what changes); the run is recorded by our watch app or Apple's Workout app. `ARCHITECTURE.md` has the reasons.
- Work the roadmap top-down: Step 0 fixes (wrong advice, unsafe load) before Step 1 (one coach: on the wrist, adapting, explaining itself), before Step 2 (breadth), before Step 3 (race day).
- **iPhone-first**: onboarding, home, run detail, training plan, profile.
- **The plan reaches the wrist two ways**: our own watch app (kept and rewritten by the owner's decision of 2026-12-26), and WorkoutKit into Apple's Workout app (F-12). Keep both saying the same prescription.
- Widget stays in scope but only as a "renders the cached target" surface.
