# Runlark

A no-excuses running app for iPhone and Apple Watch, with your running statistics on iPad. Reads your VO₂ max and runs from Apple Health, computes a daily push target, and refuses to let you skip.

iOS 26 / watchOS 26 minimum. Swift 6, SwiftUI. No accounts. No servers. Privacy label: *Data Not Collected*.

---

## What's in this folder

```
Pace Off/
├── project.yml                      ← XcodeGen spec (defines all targets)
├── PaceOff.xcodeproj/               ← Generated Xcode project — open this in Xcode
├── PaceOff/                         ← iPhone app
│   ├── PaceOffApp.swift
│   ├── Info.plist  ·  PaceOff.entitlements
│   ├── Services/   (HealthKitService, NotificationScheduler)
│   ├── ViewModels/ (TodayViewModel)
│   ├── Views/      (Statistics: the iPad's screens; Today, History, Trends, Settings, Onboarding, RunDetail,
│   │                Root, VO2MaxDetail)
│   └── Assets.xcassets/
├── PaceOffWatch Watch App/          ← Apple Watch app
│   ├── PaceOffWatchApp.swift
│   ├── Info.plist  ·  PaceOffWatch.entitlements
│   ├── Services/   (WorkoutSessionManager — HKWorkoutSession + LiveBuilder, WatchDayReceiver)
│   └── Views/      (WatchTodayView, RunView, SummaryView, SampleScreen)
├── PaceOffWatchWidget/              ← complications + Smart Stack widget
├── PaceOffWidget/                   ← Lock Screen + Home Screen widget
│   ├── PaceOffWidget.swift  ·  PaceOffWidgetBundle.swift
│   ├── Info.plist  ·  PaceOffWidget.entitlements
│   └── Assets.xcassets/
├── PaceOffShared/                   ← shared by all targets
│   ├── PushTargetEngine.swift       ← the core algorithm (PRD §7)
│   ├── VoiceCopy.swift              ← drill-sergeant voice library (PRD §8)
│   ├── RunTarget.swift  ·  Tone.swift  ·  RunRecord.swift  ·  VO2MaxSnapshot.swift
│   └── AppGroup.swift               ← shared App Group + UserDefaults keys
├── PaceOffTests/
│   └── PushTargetEngineTests.swift  ← full coverage of PRD §7.3 worked example
├── Pace Off - PRD.docx              ← full product spec
├── ROADMAP.md                       ← prioritised backlog
├── LOOP.md                          ← how Claude works the roadmap on its own
├── ARCHITECTURE.md                  ← where the app is going, and why it has no backend
├── docs/research-2026-11.md         ← the competitor research behind the roadmap (Hungarian)
├── scripts/pbxproj.py               ← adds Swift files and String Catalogs to the project without XcodeGen
├── README.md
└── .gitignore
```

---

## Build & run — quick path

The `.xcodeproj` is already generated and committed. Just open it.

```bash
open "PaceOff.xcodeproj"
```

In Xcode:

1. Select the **PaceOff** target → **Signing & Capabilities** → set your **Team** (Apple ID).
2. Repeat for **PaceOff Watch App** and **PaceOffWidget** targets.
3. The bundle identifiers (`com.paceoff.app`, `com.paceoff.app.watchkitapp`, `com.paceoff.app.widget`) and the App Group (`group.com.paceoff.app`) are pre-configured.
4. Pick a destination (iPhone 17 Pro simulator, or a real iPhone with a paired Watch) and ⌘R.

The Watch app and widget extension build and install alongside the iPhone app automatically.

### If you don't own the `com.paceoff.app` bundle prefix

Search-and-replace `com.paceoff.app` across `project.yml`, the three `*.entitlements` files, and `PaceOffShared/AppGroup.swift`, then either re-run XcodeGen or edit the bundle IDs directly in Xcode → Signing & Capabilities for each target.

---

## Build & run — XcodeGen path (regenerate the project)

[XcodeGen](https://github.com/yonaskolb/XcodeGen) generates the `.xcodeproj` from `project.yml`. Use it if you change targets, add capabilities, or just prefer not to commit the `.xcodeproj`.

```bash
brew install xcodegen
xcodegen
open PaceOff.xcodeproj
```

Re-run `xcodegen` any time you edit `project.yml`.

---

## Testing

```bash
xcodebuild test -scheme PaceOff -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

The `PushTargetEngineTests` suite covers the worked example from PRD §7.3 plus edge cases (3+ day skip restart, hard ceiling clamp on restart days too, recovery after a long run, fatigue guard, and the shown whole km staying within the day's cap).

---

## Architecture at a glance

- **`PushTargetEngine`** is pure Swift, no HealthKit imports — fully testable. Inputs: 90 days of runs, 90 days of VO₂ max, 14 days of resting HR. Output: distance, tone, reasoning.
- **`HealthKitService`** lives on `@MainActor` and exposes async methods. All reads are `HKSampleQuery` / `HKStatisticsQuery`. Background updates via `HKObserverQuery` + `enableBackgroundDelivery`. Reads the user's age from the `dateOfBirth` characteristic.
- **`NotificationScheduler`** uses `UNUserNotificationCenter` with calendar triggers. Three pushes max per day per PRD §9.1.
- **`TodayView`** is laid out like the Health app's Summary: today's target on a night-blue hero card, then Recovery and Running sections of Health-style cards with mini charts. Tap the VO₂ max card for a 12-month chart; the avatar opens Profile. The training plan has its own tab.
- **iOS app + Widget** share state via the `group.com.paceoff.app` App Group's `UserDefaults`. The iPhone app writes the day for the widget through `WidgetCache` (target, voice line, today's plan workout) on each refresh and asks WidgetKit to redraw; the widget treats anything cached on an earlier day as stale. The App Group doesn't reach the watch: the iPhone sends it the day (`WatchDay`) through WatchConnectivity, and the watch app shares it with its complications through the watch's own App Group.
- **Watch workout** uses `HKWorkoutSession` + `HKLiveWorkoutBuilder` with a running configuration. It records the GPS route, and shows the plan's current step, pace against its band, and power, stride and cadence live.

---

## Where data lives

Runlark has no database. Everything boils down to two stores:

- **Apple Health** (via HealthKit) is the source of truth for runs, VO₂ max, heart rate, running dynamics, and the user's age. Re-fetched on every refresh. The last good read is snapshotted to `health-cache.json` in the App Group container so screens render instantly; a read that is locked out or fails never replaces it, and an empty one only once it is more than 3 days old.
- **App Group `UserDefaults`** (`group.com.paceoff.app`) holds a tiny set of values: the latest computed `RunTarget` (JSON), the current voice line, notification times, the chosen voice tone, and a couple of flags (onboarding complete, ran today). This is what the widget reads so it can render instantly without re-running the algorithm.

Delete the app and you lose nothing — your runs and VO₂ max stay in Health.

---

## Where to make your first changes

- **Voice copy:** `PaceOffShared/VoiceCopy.swift`
- **Algorithm tuning:** constants at the top of `PaceOffShared/PushTargetEngine.swift`
- **Notification times:** defaults in `PaceOffShared/AppGroup.swift`, overridable in Settings
- **Visual design:** brand colours and the drawn running track in `PaceOff/Views/Design/`; the Today hero card in `PaceOff/Views/TodayView.swift`
- **VO₂ max explainer copy:** `PaceOff/Views/VO2MaxDetailView.swift`
- **App icon:** replace `1024.png` in the three `AppIcon.appiconset` folders (iPhone, widget, watch) with an opaque 1024×1024 PNG

---

## TestFlight

Every push to `main` runs `.github/workflows/testflight.yml`. It builds the app in Release for a device, then archives it, signs it automatically with Apple's cloud-managed certificates and uploads it to App Store Connect. The build appears in TestFlight once Apple has processed it, which takes 10–30 minutes. You can also start it by hand: Actions → TestFlight → Run workflow. The build number is the workflow's run number × 10 plus the attempt, so re-runs never repeat one.

The upload needs a one-time setup by the account holder. Until it's done, the job only builds and skips the upload with a notice.

1. **App ID:** developer.apple.com → Certificates, Identifiers & Profiles → Identifiers → **+** → App IDs → App.
   - Bundle ID: `com.paceoff.app`.
   - Capabilities: HealthKit, App Groups, Sign In with Apple.
   - Xcode creates the widget's and the watch app's IDs, the `group.com.paceoff.app` group and the profiles on the first run.
2. **App record:** App Store Connect → Apps → **+** → New App → iOS.
   - Name: Runlark, or the name you want on the store.
   - Bundle ID: `com.paceoff.app`.
   - SKU: anything, e.g. `paceoff`.
3. **API key:** App Store Connect → Users and Access → Integrations → App Store Connect API → Team Keys → **+**.
   - Access: **Admin**, so Xcode may create the distribution certificate and profiles.
   - Download the `.p8` file (it can be downloaded only once).
   - Note the Key ID and the Issuer ID.
4. **Secrets:** GitHub → the repository → Settings → Secrets and variables → Actions → New repository secret, three times:
   - `ASC_KEY_ID`: the Key ID.
   - `ASC_ISSUER_ID`: the Issuer ID.
   - `ASC_KEY_P8`: the whole contents of the `.p8` file.
5. **First upload:** run the workflow (Actions → TestFlight → Run workflow).
6. **Internal testing:** when the build shows in App Store Connect → TestFlight, add yourself as an internal tester. `ITSAppUsesNonExemptEncryption` is set to NO in `Info.plist`, so no export-compliance question blocks the build.

## Roadmap and the autonomous loop

`ROADMAP.md` lists what's next, in priority order, each item with its acceptance criteria. `LOOP.md` is the procedure Claude follows to take the top item to a merged PR on its own, typically from a scheduled Claude Code task with the prompt "Run one iteration of LOOP.md in this repository". Steer it by editing `ROADMAP.md`: reorder items, add new ones, or mark one `decision` to keep the loop away from it.

---

## Known gaps (intentional for MVP)

- "Start Run from iPhone" is not wired. The Start Run button was intentionally removed from `TodayView` in this milestone — start the run on the Watch.
- Live Activity for in-progress run is not yet implemented.
- The widget's status dot is green once today is done, amber then red (from noon) while it's ahead, and grey when there's no target for today; it doesn't currently know if a run is "in progress".
- No localization yet (English only).

---

## License

Personal project — all rights reserved by Attila Tamasi.
