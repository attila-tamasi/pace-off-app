# Runlark — Roadmap

The backlog the roadmap loop works through, in priority order. `LOOP.md` is the procedure; this file is the queue. Edit it freely: reorder items, add new ones, set a status. The loop reads it fresh on every run, and the topmost workable item always wins.

The items come from two sources: the full code review of 2026-10-18, re-checked against the source on 2026-10-29, and, from Step 0 on, the competitor research of 2026-11-12 (`docs/research-2026-11.md`, in Hungarian; `ARCHITECTURE.md` has the plan that came out of it). Line numbers drift: treat **Where** as a starting point and confirm the problem in the code before changing anything.

## How items work

```
### R-01 · Short title
- **Status:** todo
- **Size:** S | M | L   ·   **Merge:** auto | review
- **Problem:** what is wrong today, from the runner's point of view.
- **Where:** files and symbols to start from.
- **Done when:** the acceptance criteria. Every bullet must hold before the item is done.
```

**Status** is one of:

| Status | Meaning | The loop… |
|---|---|---|
| `todo` | Ready to build | picks the first one, top to bottom |
| `in progress (PR #n)` | A PR is open for it | finishes that PR before starting anything new |
| `done (PR #n)` | Merged | skips it |
| `blocked: <reason>` | Tried and stuck | skips it until a person edits the reason away |
| `decision` | Needs the owner's call | never touches it |

**Merge:** `auto` items are merged by the loop once CI is green and its own review is clean. Since 2026-11-08 every item is `auto`: the owner asked that nothing wait for their approval. A PR that changes entitlements, signing, `Info.plist` privacy strings, legal text or App Store-facing copy, or removes a feature, still merges, but says so in its title and in the run's report.

**Size:** S is a few lines to one file, M is one feature across a few files, L is several PRs. The loop splits an L item into sub-items (`R-05a`, `R-05b`…) in this file before starting it.

---

## Direction (2026-11-12)

The owner's goal: Runlark is the runner's alpha and omega. What that can mean without a server, from the research: **the number-one coach for runners with an iPhone and an Apple Watch.** Runlark owns the start of the day (what to run, and why) and the end (how it went, and what changes because of it). On the watch the run is recorded by Runlark's own app or by Apple's Workout app, as the runner likes (D-01); recording on the iPhone is still open (D-10).

What the research found, in the order it shapes this file:

- **Injury is why runners stop** (48% of beginners who quit). The clearest load signal is one run much longer than anything in the last 30 days, not the week's total (BJSM 2025, 5,205 runners). No large app caps the single run yet. → R-11
- **Runlark gives two prescriptions on a plan day, and its plan adapts paces only.** Runna, the benchmark coach at US$119.99 a year, moves and skips sessions and re-plans, but has no pause and is criticised for paces that are too fast. → R-10, F-17, F-21
- **Apple leaves the prescription open.** Its Readiness score labels the day and runs only on the newest watches; Workout Buddy has no plan and no developer API. WorkoutKit puts our plan into Apple's Workout app. → F-12
- **The on-device model can phrase, not decide.** It runs from iPhone 15 Pro and, as far as the evidence shows, doesn't write Hungarian. Facts and templates are the product; the model is an optional last layer. → R-12, F-19
- **No backend.** Nothing through Step 3 needs one. The limits, and the four cases that would need one, are in `ARCHITECTURE.md`.
- **What is free at launch stays free.** Every paywall added later drew a backlash: Strava's yearly recap, Runna's beginner plans, Garmin Connect+. → D-11

The queue follows four steps. The file's order is the loop's order.

| Step | Aim | Items, in order |
|---|---|---|
| 0 | Safe and consistent advice | R-12, R-10, R-11, Q-13 |
| 1 | One coach: on the wrist, adapting, explaining itself, in the runner's units and language | F-12, F-14, F-17, F-13, F-18, F-20, F-15, F-16, F-01, F-08, F-19, F-21 |
| 2 | Breadth: more runners, and more of their running | F-10, F-22, F-05, F-23, F-03, F-04, F-31, F-30, F-25, F-07, F-24, F-32, F-27, F-26, F-28, F-29, F-33, F-34, F-06 |
| 3 | Completeness: race day, and the decisions that open new ground | F-35, then "Needs a decision" |

F-01 (miles) and F-08 (languages) come before the coach's note on purpose: the note is mostly copy, and copy written after them is born in the runner's units and language.

## Owner's part

What only the owner can do. None of it stops the loop's next item; each holds something back.

- [ ] **TestFlight** (T-01): the App ID, the App Store Connect app record, the API key and the three repository secrets (README "TestFlight"). Until it's done, merged changes don't reach a device through TestFlight.
- [x] **WeatherKit** for the App ID (F-10). Turned on by the owner, 2026-12-26.
- [ ] **A look on a device.** The Visual check queue below holds every UI change since PR #17, none ticked.
- [ ] **Three short checks on a real iPhone and Apple Watch** that the research couldn't settle:
  - after F-12b: how many workouts `WorkoutScheduler` accepts, and whether Workout Buddy speaks during one of ours;
  - any time: whether the on-device model lists Hungarian (`SystemLanguageModel.default.supportedLanguages`).
- [ ] **App Store Connect:** Health & Fitness apps distributed in the EEA, the UK or the US now declare whether they are a regulated medical device. Runlark gives training advice, not diagnosis; the declaration is the owner's to make, before the first submission.
- [ ] **Decisions**, under "Needs a decision".

---

## Step 0 · Safe and consistent advice

These tell the runner the wrong thing, or prescribe a load the evidence warns against. They go before any feature.

### R-12 · The Apple Intelligence rewrite can change the numbers
- **Status:** done (PR #53)
- **Size:** S   ·   **Merge:** auto
- **Problem:** Today's voice line and the push text are rewritten by the on-device model, and the result is accepted on its length alone. A rewrite that turns "6 km" into "8 km", or adds a number, would go out as the day's advice. The code's comment says such lines are rejected; nothing does it. The rewrite also runs in the background refresh, where the system rate-limits the model, and it runs twice per refresh.
- **Where:** `AppleIntelligenceCopy.sanitize` (length only); its call sites in `TodayViewModel.refresh` and `BackgroundRefreshService`.
- **Done when:**
  - A pure, tested check in `PaceOffShared` (`NarrationCheck`) accepts a rewrite only when it carries exactly the numbers of the original, each as often, in any order, and stays within the length cap. A rewrite that fails falls back to the canned line.
  - The background refresh uses the canned lines and never calls the model.
  - The foreground refresh reuses an accepted rewrite while the canned line it came from is unchanged.
  - Tests: a changed number, an added one, a dropped one, a number written as a word ("six"), decimals, and a pace band ("5:25–5:45/km").

### R-10 · A plan day has two prescriptions
- **Status:** done (R-10a PR #54, R-10b PR #55)
- **Size:** L   ·   **Merge:** auto
- **Problem:** With a plan active, Today's big number is the daily-target engine's distance and the plan's workout is a label under it. "Target hit" is judged against the engine's number. A push can name two distances: "Today's plan: 8.0 km · 5:25–5:45/km. Yesterday: done. Today: 6 km." On a plan rest day the push says rest while Today still shows a target. Once F-12 sends the plan's workout to the watch, the wrist and the phone would disagree as well.
- **Decision (Claude, 2026-11-12; the owner can reverse it):** on a day with a plan run, the plan's workout is the day's prescription, and readiness changes that workout instead of a second number. A plan rest day shows as rest. Without a plan, or before a plan's first week, the daily target works as today.
- **Defaults (the owner can change them here):**
  - Green, or no readiness yet: the plan's workout as written.
  - Yellow: the plan's distance at easy pace. A quality session loses its fast part.
  - Red: an easy run of at most 60% of the plan's distance, the factor a red day already uses.
  - Race day: readiness never changes the race.
  - "Target hit" is the plan's completion rule, 85% of the day's prescribed distance.
- **Where:** `TodayView` (the hero's `displayedDistanceKm`, the "Target hit" badge), `TodayViewModel.refresh`, `VoiceState` / `VoiceCopy`, `DailyPushPlanner` (the body joins the plan line and the voice line), `WidgetCache`, `PaceOffWidget`.
- **Sub-items:**
  - **R-10a · The day's prescription** (M), **done (PR #54)**: a pure function in `PaceOffShared` (`DayPrescription`) takes the plan day's status, the readiness verdict and the engine's target, and returns the one prescription for today: its kind (run, rest, strength, race), distance, pace band or "easy", and what changed it. Tests cover each default above, no plan, a plan that hasn't started, a rest day and a strength-only day.
  - **R-10b · Every surface reads it** (M), **done (PR #55)**: Today's hero, its badge and its voice line, the pushes, the widget and its cache. Done when no screen or push shows the engine's number on a plan-run day, a push never names two distances, and a plan rest day shows as rest.

### R-11 · One run can jump far past anything recent
- **Status:** done (PR #56)
- **Size:** M   ·   **Merge:** auto
- **Problem:** The daily target is capped at 1.4× the median run of the last 14 days, so it can ask for a run well past the runner's longest recent one: a runner whose runs are all about 5 km can be sent 6.4 km, a 29% jump (the PRD's own example, pinned in `PushTargetEngineTests`). A plan workout isn't checked against what was actually run: after three missed long runs, the fourth is still the plan's number. The largest study of running load (BJSM 2025; 5,205 runners, 588,071 runs) found the overuse-injury rate 64% higher after a run more than 10% longer than the longest of the previous 30 days, and 128% higher when it more than doubled. Week-to-week change showed no link.
- **Defaults (the owner can change them here):**
  - No prescribed run is longer than 110% of the longest run of the previous 30 days.
  - It applies to the daily target and to today's plan workout (through R-10's prescription). The plan keeps its own numbers until F-21 rebuilds it from what was run.
  - With no run in the last 30 days, the restart rules apply as today.
  - Race day is never cut.
  - A capped day says so in one line: "Kept to 11 km: 10% past your longest run of the last 30 days."
  - The copy never promises fewer injuries. The study is observational, and most injuries in it followed runs with no jump.
- **Where:** `PushTargetEngine` (the caps, `RunTarget`), `DayPrescription` (R-10a), `TrainingPlanReconciler.todayStatus`.
- **Done when:**
  - A pure, tested function gives the day's single-run cap from the runs of the previous 30 days.
  - The daily target never exceeds it, its reasoning names the cap when it applied, and the whole km shown stays within it (R-04's rule).
  - Today's plan workout, when over the cap, is shown and pushed at the cap with the line above, and the plan's own number shows beside it.
  - Tests: the runner whose runs are all 5 km; a long run after three missed weeks; a runner back after 31 days; race day.

### Q-13 · The iPhone app declares things it doesn't do
- **Status:** done (PR #57)
- **Size:** S   ·   **Merge:** auto (the PR's title says it changes `Info.plist` privacy strings and background modes)
- **Problem:** `PaceOff/Info.plist` still carries an earlier "record on iPhone" plan: a Health write description ("saves running workouts you start in the app"), a motion description and the `remote-notification` background mode. `HealthKitService.requestAuthorization` asks for write access too. No iPhone code writes a workout, reads motion or receives a remote push. The Health permission sheet promises a feature that isn't there, and App Review asks about access that is declared and unused.
- **Where:** `PaceOff/Info.plist`, `HealthKitService.requestAuthorization` (`writeTypes`), `PaceOff.entitlements`.
- **Done when:**
  - The iPhone app asks Health for read access only, and the three leftovers are gone.
  - The watch target, which does write workouts, keeps what it needs.
  - README and SPEC say the same. If D-10 (recording on iPhone) is approved, they come back with it.

---

## Step 1 · One coach: on the wrist, adapting, explaining itself

### F-12 · Plan workouts on Apple Watch
- **Status:** done (F-12a PR #58, F-12b PR #59)
- **Size:** L   ·   **Merge:** auto
- **Problem:** The plan's paces only live on the phone. During the run nothing tells the runner they're too fast or too slow. Sending the workout to the watch is the baseline for plan apps on Apple Watch: Runna and TrainingPeaks do it, and Run With Hal is marked down for not doing it.
- **Approach:** WorkoutKit (Apple's framework, iOS 17+) schedules custom workouts into the Watch's own Workout app, with pace alerts, under Runlark's name and icon. No watch app of ours is involved. If this works well, D-01 can be settled by hiding our watch app. Workout Buddy can't be driven by an app; whether it speaks during a scheduled workout is one of the owner's checks.
- **Defaults (the owner can change them here):**
  - A Plan tab switch "Send workouts to Apple Watch", off until turned on.
  - When on, the next 7 days' run workouts are scheduled, and rescheduled whenever the plan changes or retunes. The watch shows workouts from 7 days back to 7 days ahead.
  - Today's entry follows the day's prescription (R-10, R-11) when the phone refreshes; later days are the plan's.
  - Rest days, races and strength sessions aren't sent. Ending the plan removes them.
  - The number of workouts the system accepts isn't documented (15 in Apple's 2023 talk, 50 in developer reports from 2024): read `WorkoutScheduler.maxAllowedScheduledWorkoutCount` at run time and never schedule more.
- **Sub-items:**
  - **F-12a · Workout to blocks** (M), **done (PR #58)**: a pure function in `PaceOffShared`, with no WorkoutKit import. It turns a plan `Workout` into warm-up, work and recovery blocks and cool-down, each with its distance and pace band. Interval sessions repeat their work block; easy, long, tempo and marathon-pace runs are one work block with the pace alert. Tested.
  - **Decision (Claude, 2026-11-12, F-12a; the owner can reverse it):** a tempo run follows the threshold session, as its notes and distance already do in the generator, rather than one work block. No plan generates a tempo run today, so nothing changes for a runner.
  - **F-12b · Scheduling** (M), **done (PR #59)**: `WorkoutScheduler` authorization, building `CustomWorkout`s from the blocks, scheduling and removing them, and the Plan tab switch. The cloud can't prove this one: its Visual check line asks the owner to run one scheduled workout on a real watch.

### F-14 · Best efforts and automatic PBs
- **Status:** done (F-14a PR #60, F-14b PR #61)
- **Size:** M   ·   **Merge:** auto
- **Problem:** A PB is only what the runner types in. Faster efforts inside ordinary runs never improve the race prediction or the plan's VDOT.
- **Sub-items:**
  - **F-14a · Finding them** (M), **done (PR #60)**: a pure, tested function (`BestEfforts`) finds a run's fastest 1 km, 5 km, 10 km and half marathon from its route, interpolating between points and leaving out GPS jumps (over 10 m/s); and the merge that keeps the faster of each across runs and says which improved.
  - **F-14b · Keeping them** (M), **done (PR #61)**: `HealthKitService` reads the routes of runs not yet looked at (the last 90 days at first, then each new run), the bests are kept in App Group defaults (with the runs already looked at, so a route is read once), a new best gets one notification, it becomes the PB for its distance (5 km, 10 km, half; Q-04's PB tied to its distance) when faster than the stored one, and Profile and run detail show the bests.

### F-17 · Paces from what the runner actually ran
- **Status:** done (F-17a PR #62, F-17b PR #63)
- **Size:** M   ·   **Merge:** auto
- **Problem:** Plan paces and the retune take Health's VO₂ max first, and a PB only when there is none (`resolveVDOT`). In two lab studies the Apple Watch estimate read about 6 ml/kg/min low on average (13% error; only 14% of people landed in the right fitness band), and a few units of VDOT move every pace by many seconds per km. A recent hard run says more than the estimate, and F-14 finds those. Today a new best changes nothing in the plan while a VO₂ max reading exists.
- **Defaults (the owner can change them here):**
  - The plan's VDOT is the higher of two: the best VDOT among the 5 km, 10 km and half-marathon best efforts of the last 90 days, and Health's latest VO₂ max. A runner who raced lately gets paces from the race; one who only jogs isn't slowed down to the jog.
  - Without either: the typed PB, then the beginner default, as today.
  - The 1 km best effort never sets paces: a short effort overstates endurance.
  - The plan's detail says where its paces come from: "Paces from your 10 km on 3 Nov (48:12)" or "Paces from your VO₂ max in Health (46.1)".
- **Where:** `TrainingPlanGenerator.resolveVDOT`, `TrainingPlanInputs`, `BackgroundRefreshService` (the retune resolves VDOT the same way), `GoalPredictionService`, F-14's store.
- **Done when:**
  - The rule is one pure function, used by the picker, the retune and the prediction.
  - The plan records its pace source and the detail screen shows it.
  - Tests: a recent race above the estimate, only easy runs below it, neither, and an effort older than 90 days.
- **Sub-items:**
  - **F-17a · The plan** (M), **done (PR #62)**: `PaceSource` resolves the VDOT by the rule above for the plan picker, the rebuild before a plan starts and the background retune; the plan records its source and the detail screen shows it.
  - **F-17b · The prediction** (S), **done (PR #63)**: `GoalPredictionService` reads the same recent best efforts. Today it projects from whole recent runs (Riegel) and the PB; a 10 km best inside a half-marathon run is a better basis than the whole run.

### F-13 · Sleep in readiness
- **Status:** done (F-13a PR #64, F-13b PR #65)
- **Size:** M   ·   **Merge:** auto
- **Problem:** Readiness reads HRV and resting heart rate, not sleep, the most common reason a runner isn't ready. In a cohort of 339 runners, poorer sleep went with a 36% higher injury risk.
- **Defaults (the owner can change them here):**
  - Last night's time asleep (Health's sleep analysis, asleep stages only) against the runner's 14-night average.
  - Only the time asleep counts, never its split into stages: against a sleep lab the Apple Watch under-read deep sleep by 43 minutes.
  - 15% or more short is yellow; 30% or more short is red.
  - It joins HRV and resting HR in "the worst one sets the day", and in "two signals off is red".
  - It needs 5 nights before it counts.
  - Readiness works as today without sleep data.
- **Done when:**
  - `ReadinessEngine` takes sleep, with tests.
  - `HealthKitService` reads sleep. The new read type is asked on the next authorization; the Health usage text already covers it.
  - The readiness screen shows a third signal card, and the readiness sentence names sleep when it's the cause.
- **Sub-items:**
  - **F-13a · The signal** (M), **done (PR #64)**: `SleepNight` (asleep intervals to nights), `ReadinessEngine` grades sleep and names it in the sentence, `HealthKitService` reads sleep and the foreground refresh asks for the new type once, the snapshot keeps the nights.
  - **F-13b · The screen** (S), **done (PR #65)**: the readiness screen's third signal card (last night against the 14-night average, with its own grade) and the "how they combine" copy with three signals.

### F-18 · A memory: what was prescribed, and what was run
- **Status:** done (PR #66)
- **Size:** M   ·   **Merge:** auto
- **Problem:** Runlark keeps nothing about a day once it's over. A run gets a new `id` on every Health read, `RunRecord.targetDistanceMeters` and `hitTarget` are never filled, and the prescription shown on a past day can't be found again. The run review, plan adherence for past weeks, shoes, the recap and an adaptive plan all need it.
- **Where:** `RunRecord` (identity), `HealthKitService.toRunRecord` (`workout.uuid`), `AppGroup` (`containerFiles`), `TodayViewModel.refresh` and `BackgroundRefreshService` (where the day is computed), `HealthDataCache` (the actor-and-JSON pattern to follow).
- **Done when:**
  - A run's `id` is its Health workout UUID, the same on every read.
  - `RunLedger`, an actor in `PaceOffShared` writing `run-ledger.json` in the App Group container, records for each day the prescription as it was shown (kind, distance, pace band, what changed it) and for each run the day it belongs to. A fresh sync writes today's row, a later refresh the same day replaces it, and past days are never rewritten.
  - The file is versioned, decodes when fields are missing, starts empty when unreadable, and joins `AppGroup.containerFiles`, so Delete My Data and sign-out erase it.
  - Nothing in it leaves the device (`ARCHITECTURE.md`, the iCloud rule).
  - Tests: write and read, the same-day replacement, a past day kept, a corrupt file.

### F-20 · The runner's own word in readiness
- **Status:** done (F-20a PR #67, F-20b PR #68, F-20c PR #69)
- **Size:** M   ·   **Merge:** auto
- **Problem:** Readiness hears the watch, never the runner. Sore legs, a cold or a rough night with a child never reach HealthKit. Self-reported measures follow training load more sensitively and consistently than objective ones (a review of 56 studies), and the one trial in which HRV-guided training beat a fixed plan for recreational runners (10 km time down 6.2% against 2.9%) combined HRV with how recovered the runners felt.
- **Defaults (the owner can change them here):**
  - One optional question on Today each morning, one tap: Fresh, Normal, Tired, Sore, Unwell. No reminder, no streak, nothing happens when it's skipped.
  - Tired or Sore counts as one signal off: yellow alone, red with another signal off.
  - Unwell is red, and the day's advice is rest. Once F-21c exists, Today offers to pause the plan.
  - Fresh never overrides a yellow or red from the watch.
  - The answer is stored with the day in the ledger (F-18) and stays on the device.
- **Done when:**
  - `ReadinessEngine` takes the answer, with tests.
  - Today asks once a day, and the answer can be changed.
  - The readiness screen shows it as its own signal card.
- **Sub-items:**
  - **F-20a · The signal** (S), **done (PR #67)**: `CheckIn` (the answer, kept in App Group defaults for today only), `ReadinessEngine` grades it (tired or sore one signal off, unwell red with "rest today", fresh never lifts the watch) and the run ledger keeps it with the day. Both refreshes read it.
  - **F-20b · The question** (M), **done (PR #68)**: Today's one-tap question ("How do you feel?"), folding to "You feel tired today · Change" once answered, clearable; an answer works the day out again (readiness, target, prescription, pushes, widget, watch) without a new Health read; the readiness screen's "How you feel" card.
  - **F-20c · Unwell means rest** (S), **done (PR #69)**: on Unwell the day's prescription becomes rest on every surface (Today's hero, the pushes, the widget, the watch schedule), with "You said you're unwell, so today is rest"; the race day is left alone.

### F-15 · Easy runs that weren't easy
- **Status:** done (F-15a PR #70, F-15b PR #71)
- **Size:** M   ·   **Merge:** auto
- **Problem:** The most common amateur mistake, running easy days too hard, goes unnoticed.
- **Defaults (the owner can change them here):**
  - Five heart-rate zones from max HR: the highest seen in the last 90 days of runs, else 208 − 0.7 × age.
  - A plan easy or long run, or any run on a yellow or red readiness day, with more than 20% of its time above zone 2, gets a note on its run detail and in the week screen: "35% of this easy run was in zone 3 or above. Slow down to keep it easy."
- **Done when:**
  - A pure, tested function gives time in zones from heart-rate samples.
  - Run detail shows a zone bar.
  - The week screen shows the week's easy/hard balance.
  - The notes above appear.
- **Sub-items:**
  - **F-15a · The zones** (S), **done (PR #70)**: `HeartRateZones` (max HR from the 90-day peak Health now reads, else 208 − 0.7 × age; five zones at 50/60/70/80/90%; time in zones from samples, a pause counting at most a minute) and `EasyRunCheck` (meant easy from the day's ledger row; the note above 20%).
  - **F-15b · Showing it** (M), **done (PR #71)**: run detail's zone bar and note, and the week screen's easy/hard balance with the notes.

### F-16 · Siri, Shortcuts and Control Center
- **Status:** done (PR #72)
- **Size:** M   ·   **Merge:** auto
- **Problem:** Today's prescription needs the app or the widget; there's no voice or one-tap way. App Intents have no fitness schema, and custom actions for Siri's AI reach the App Store only in spring 2027 (not in the EU), but the entities and actions built now are what it will use.
- **Done when:**
  - App Intents answer "What's my run today?" (the day's prescription, R-10) and "How ready am I?" (readiness and its sentence) from the cached day (`WidgetCache`), without opening the app and without HealthKit in the intent.
  - App Shortcuts phrases are listed.
  - A Control Center control opens Today.
  - A day cached on an earlier date answers "Open Runlark to get today's target", as the widget does.

### F-01 · Kilometres or miles
- **Status:** done (F-01a PR #73, F-01b PR #74, F-01c PR #75, F-01d PR #76)
- **Size:** L   ·   **Merge:** auto
- **Problem:** "km" and "/km" are hard-coded everywhere, and decimals ignore the locale. A runner in the US or the UK can't use the app as it is.
- **Sub-items:**
  - **F-01a · One formatter** (M), **done (PR #73)**: a unit setting (default from the locale) and one formatter in `PaceOffShared` for distances, paces and speeds, with tests. The engines keep working in metres. Whole-unit rounding rules (R-04's "never above the cap") hold in miles too.
  - **F-01b · The day's words** (M), **done (PR #74)**: the day in the runner's unit everywhere it's said: the daily target in whole miles or km (under its cap), plan workouts, the voice lines, the pushes, the cap note, the widget, Siri, and Today's hero and plan line.
  - **F-01c · The screens and the setting** (M), **done (PR #75)**: History, Trends, run detail, the week, Profile, the plan screens and best efforts through the formatter; a Kilometres/Miles choice in Profile's preferences.
  - **F-01d · Session notes, splits and the mile** (M), **done (PR #76)**: quality-session notes ("WU 2 km · 3 × 1.6 km @ T …") written in the runner's unit, run detail's splits per mile, the "s/km" in the pace-decay note, and the mile as a best effort.

### F-08 · Languages: Hungarian first
- **Status:** todo (F-08a1 PR #77, F-08a2 PR #78, F-08a2b PR #79, F-08a3 PR #80 done; F-08a3b next)
- **Size:** L   ·   **Merge:** auto
- **Problem:** The app is English only. Hungarian is the first target language. The on-device model doesn't write Hungarian as far as the evidence shows, so for a Hungarian runner the canned lines and the templates are the whole product.
- **Sub-items:**
  - **F-08a · A String Catalog and the rule** (L, split by area below): every user-facing string goes through the catalog, including notifications, `VoiceCopy`, plan and session notes. Keys are the English text, so the unit tests keep asserting English. Dates and numbers use the locale. `CLAUDE.md` gains the rule that new copy ships in every supported language. **Done when:** CI's exported string list (the "Export localizable strings" step) holds every string a runner reads.
    - **F-08a1 · The catalogs** (S), **done (PR #77)**: `Localizable.xcstrings` in the app and the widget, the compiler extracting strings (`SWIFT_EMIT_LOC_STRINGS`), CI exporting the list to its log and a "localizations" artifact, `scripts/pbxproj.py` adding catalogs, and the rule in `CLAUDE.md`.
    - **F-08a2 · The daily screens** (M), **done (PR #78)**: Today, History, Trends, run detail, the week, readiness, HRV and resting HR, VO₂ max, and the shared `MetricCard`, `MetricSectionHeader` and `BrandHero`. Helpers that take a label take a `LocalizedStringKey`; text built in a view uses `String(localized:)`, with whole sentences rather than glued fragments where the words move ("8% below your 30-day baseline…"), and "1 day" / "%lld days" as separate keys. Decimals that `String(format:)` wrote with a fixed "." go through the locale; History's month headers use a localized template.
    - **F-08a2b · Onboarding, Profile, the plan screens, sign-in and legal** (M), **done (PR #79)**: the same for `OnboardingFlow`, `OnboardingStepScaffold`, `ProfileView`, `ProfileEditView`, `PlanTabView`, `TrainingPlanDetailView`, `TrainingPlanPickerView`, `TrainingPlanSettingsView`, `AuthGateView`, `SplashView`, `LegalView` and `LegalLinksFooter` (the PR says it touches legal copy).
    - **F-08a3 · The day's words** (M), **done (PR #80)**: the text `PaceOffShared` writes about the day goes through `String(localized:)`: `VoiceCopy` (its decimal in the runner's locale), `DayPrescription`'s adjustment notes, `ReadinessEngine`'s sentences (the red day's list of causes joined by a localized "and"), the check-in answers, the tone names, `SingleRunCap`'s note and `RunWindowPlanner`'s reason line. The unit tests keep asserting English.
    - **F-08a3b · Plan and run copy** (M): the same for `TrainingPlan` (workout kinds, tiers, strength sessions, plan names), the generator's session notes (stored in English, said in the runner's language at display: "WU", "CD", "jog" and the fixed sentences), `UserProfile`'s goals, `PaceSource` notes, `GoalPredictionService`'s lines and the countdown (Profile compares it with "today": give it a flag instead), `PaceDecayAnalyser.headline`, `WeekReview`, `EasyRunCheck` and the best-effort names.
    - **F-08a4 · Notifications, the widget and Siri** (M): `DailyPushPlanner`, `BestEffortLog`'s notification, `NotificationScheduler`'s actions, `WidgetCache` and the widget's views, `SiriAnswer`, the App Intents' titles and phrases (`LocalizedStringResource`), and the `Info.plist` strings through an `InfoPlist.xcstrings`.
  - **F-08b · Hungarian** (M): Hungarian added to the project's regions and both catalogs, complete translations, in the informal register a running friend would use. The Apple Intelligence rewrite is skipped when the model doesn't support the app's language (ask `supportsLocale`, don't keep a list).

### F-19 · The coach's note: how the run went, and why today's is what it is
- **Status:** done (PR #91)
- **Size:** L   ·   **Merge:** auto
- **Problem:** Runlark never says how a run went against what it was for. The "target hit / missed" copy exists and nothing fills it (`RunRecord.hitTarget`, the History icon); the pacing headline on run detail doesn't know the workout's intent; Today's reasoning doesn't say which signal changed the day. Runna gives a pace verdict after every paced run and Stryd a written recap. Strava and Garmin sell AI summaries that reviewers call thin, because they don't know what the run was for. Runlark knows: it wrote the prescription.
- **Approach** (`ARCHITECTURE.md`, "Apple Intelligence"): a pure function builds the facts and the verdict. A template turns them into two or three sentences and one tip, for every runner in every language. On phones with Apple Intelligence the on-device model may rephrase them, checked against the facts, never in the background. This is the app's first real Apple Intelligence feature, and it replaces F-02.
- **Sub-items:**
  - **F-19a · Run review** (M): `RunReviewFacts` from the run and the day's prescription in the ledger (F-18): distance against prescribed, average pace against the band, the fade from `PaceDecayAnalyser`, the share of time above zone 2 (F-15), whether the single-run cap applied. A verdict: on plan, too fast, too slow, cut short, went long, easy run too hard, unplanned. Template text for each. Run detail leads with the note, History rows show hit or missed, and one notification follows a run. Tests for each verdict.
  - **F-19b · Why this today** (M): `DayReasoningFacts` from `DayPrescription`: the signals that moved today's prescription, strongest first (readiness and which signal, yesterday's run, the plan's week, the single-run cap, the forecast once F-10b exists), each with its number. Today's hero opens it, and the morning push leads with the strongest reason. Tests.
  - **F-19c · In Apple Intelligence's words** (M): the on-device model (Foundation Models, guided generation) rephrases a note. Done when:
    - it runs only in the foreground, after a prewarm, never in the background refresh;
    - a rewrite shows only when `NarrationCheck` (R-12) passes and the verdict is unchanged, else the template stays;
    - nothing is asked when the model is unavailable or doesn't support the app's language;
    - an accepted rewrite is cached with its note in the ledger;
    - the note is marked "Written by Apple Intelligence", Profile has a switch for it, and "Report this note" puts the template back;
    - its Visual check line asks the owner to read ten notes on a real phone.
- **As built** (one PR, by the owner's direct request, 2026-12-26):
  - A tempo or threshold session's average isn't judged, because it holds the warm-up; its fastest km is. Intervals are judged by distance only.
  - A run is held against what the day asked for before it: the daily target moves once a run is in Health.
  - "Report this note" is called "Use the original wording", since nothing is sent anywhere.
  - Apple Intelligence rewords the note after a run. The "Why this today" list keeps the app's words.
  - The push after a run is template text, and the readiness lead in the morning push leaves the body's numbers out, since a Lock Screen shows it.

### F-39 · Today's number changes after the run
- **Status:** todo
- **Size:** S   ·   **Merge:** auto
- **Problem:** Without a plan, the daily target is worked out again with today's run counted in, so Today's big number can change right after the run it was for. The coach's note already uses the number from before (`DayPrescription.beforeTodaysRuns`); the hero, the widget and Siri don't.
- **Done when:** once there's a run today, every surface keeps showing the prescription from before it. Tests.

### F-37 · "Not feeling it today": the ten-minute minimum
- **Status:** done (PR #86)
- **Size:** M   ·   **Merge:** auto
- **Problem:** On a day the runner doesn't feel like running, Runlark asks for the whole run or nothing, and nothing wins.
- **Done when:**
  - One tap on Today, or on the afternoon push, swaps the day's run for ten easy minutes on Today, the pushes, the widget, Siri and the watch, and it can be undone the same day.
  - Ten minutes count as a done day, in the week's review too.
  - It isn't offered on a rest day, on red readiness, after "Unwell", or once there's a run today.
  - The run ledger keeps that the runner chose the minimum; after three in seven days Today points to the plans. Easing the running plan itself waits for F-21.

### F-38 · Two futures: your VO₂ max in eight weeks
- **Status:** done (PR #88)
- **Size:** M   ·   **Merge:** auto
- **Problem:** The VO₂ max screen says where the runner stands and how far they've slipped, not where they're heading.
- **Done when:**
  - The VO₂ max screen shows two bands eight weeks ahead: with three runs a week, and if nothing changes.
  - The rates come from published research, cited in the code.
  - It's always a band, called an estimate, and it isn't shown with too few readings.
  - The calculation is a pure function with tests.

### F-21 · A plan that adapts
- **Status:** todo
- **Size:** L   ·   **Merge:** auto
- **Problem:** After a plan is chosen only its paces change. A skipped run, a week of flu, a holiday or a second race changes nothing in the weeks ahead, and the only action in Plan Settings is "End this plan". Runna lets a runner drag a session within its week, skip it with a re-plan, switch to a holiday mode and add a tune-up race; it has no pause, and a session can't leave its week. Stryd pauses and resumes with a preview of what changes. A real pause and moves across weeks are where the benchmark can be passed.
- **Approach:** one primitive, "rebuild from here". The generator makes the remaining weeks again from today, for the same race day (or the plan's original last day), tier, long-run day and kit, from the runner's current VDOT and what the ledger says was run. Finished weeks stay as they were. Every change is shown before it applies and can be undone.
- **Defaults (the owner can change them here):**
  - A missed long run or quality session is never made up by adding it elsewhere.
  - After 7 days or more without a run, the first week back is at most 70% of the last week that was run, easy runs only.
  - With a race date, a pause shortens the build and the race stays. Without one, the plan's last day moves by the length of the pause.
- **Sub-items:**
  - **F-21a · Rebuild from here** (M): the generator primitive, with tests (the same race day; the first rebuilt week starts from the longest run of the last 30 days under R-11's rule; no week over the 10% ramp; the taper intact). A preview sheet says what changes, with accept and undo. Plan Settings gains "Runs per week", "Long run day" and "Cross training" as changes that rebuild. This is also what D-07 needs, if the owner chooses to offer rebuilds after generator fixes.
  - **F-21b · Skip or move a session** (M): from the Plan tab, a session can be skipped, or moved to another day of this week or the next. A pure function checks the week (no hard session the day before the long run, no two hard days in a row, one full rest day stays) and warns instead of forbidding. A missed long run rebuilds the next week from what was run.
  - **F-21c · Pause and resume** (M): "Pause the plan" with a reason (ill, injured, away). While paused there are no plan pushes and Today shows the daily target, or rest when the runner said Unwell (F-20). Resuming rebuilds from here, and the shortfall line says what the pause cost.
  - **F-21d · A tune-up race** (M): a second race on a date inside the plan. The day before is rest, the two days before carry no hard session, the race replaces that week's long run or quality session, and the two days after are easy or rest.

---

## Step 2 · Breadth: more runners, and more of their running

### F-10 · Morning weather: what to run, and when
- **Status:** done (F-10a PR #48, F-10b PR #89)
- **Size:** L   ·   **Merge:** see the sub-items
- **Problem:** Runlark says how far to run, not when. The owner wants the app to check each morning's forecast in the background and send a notification saying what to run and when.
- **Approach:** WeatherKit (Apple's system framework: no third-party service, key or server of ours) and Core Location's When In Use permission at approximate accuracy. The background refresh fetches the day's hourly forecast; a pure planner picks the run's window; the morning push carries it. iOS decides when background refreshes run, so the push uses the last forecast fetched before it and leaves the weather out when that's over 12 hours old.
- **Owner's part, before F-10b:** turn on WeatherKit for the app's App ID (developer.apple.com → Certificates, Identifiers & Profiles → Identifiers → the app → App Services → WeatherKit). Check the privacy label: the location goes only to Apple's WeatherKit, never to a server of ours, so *Data Not Collected* should still hold.
- **Defaults (the owner can change them here):**
  - Location is asked for from a Profile switch, "Weather-aware advice", off until turned on; not in onboarding.
  - The window is within the runner's waking day (from the morning push hour to 21:00) and avoids rain, temperature over 25 °C or under −5 °C feels-like, strong wind and darkness, in that order.
  - When the whole day is bad, the push names the least bad window and says so.
  - Heat over 25 °C adds "go by effort, not pace" to the plan workout's pace band.
- **Sub-items:**
  - **F-10a · Run-window planner** (M, `auto`), **done (PR #48)**: a pure function in `PaceOffShared` that takes an hourly forecast (temperature, feels-like, precipitation chance and amount, wind, daylight) plus the day's run (plan workout or target; none on a rest day) and returns the window and a one-line reason ("Dry and 12 °C 07:00–09:00; rain from 16:00"). Tests: rain all afternoon, a hot midday, strong wind, rain all day, a rest day.
  - **F-10b · Forecast in the morning push**, **done (PR #89)** (M, `auto`; it adds the WeatherKit entitlement and a location privacy string, so its PR says so): the Profile switch and location request, WeatherKit in `BackgroundRefreshService` and the foreground refresh, the forecast cached in the App Group, and `DailyPushPlanner`'s morning body leading with the window. Done when the morning push names the window whenever a fresh forecast exists, and reads exactly as today without location or forecast.

### F-22 · Heat changes the pace, not only the hour
- **Status:** done (PR #90); its line in the reasoning came with F-19b (PR #91)
- **Size:** M   ·   **Merge:** auto
- **Problem:** F-10's only word on heat is "go by effort, not pace" above 25 °C. Runna shipped Adapt for Heat in July 2026: pace targets change with the feels-like temperature, the session's length and its type. Running performance is best at 7.5–15 °C WBGT (about 10–17.5 °C in the air) and falls 0.3–0.4% for each degree outside it, more for slower runners, so a 25 °C threshold comes late.
- **Defaults (the owner can change them here):**
  - Above 15 °C feels-like in the run's window, each pace band slows by 0.4% per degree, up to 8%. Above 25 °C "go by effort, not pace" stays as well.
  - The prescription says so: "Paces eased 4% for 26 °C."
  - No change below 15 °C, and never a faster band.
  - When the window is in the dark, the push adds one line suggesting a Check In in Messages. Apple's Check In tells a contact when the runner is back; it needs no server and no access of ours.
- **Done when:** the rule is a pure, tested function over the forecast and the workout; `DayPrescription` applies it and names it in the reasoning (F-19b); the workout sent to the watch (F-12) carries the eased band.

### F-05 · Voice choice
- **Status:** todo
- **Size:** M   ·   **Merge:** auto
- **Problem:** The Profile "Voice: Drill Sergeant" row looks like a setting but can't be changed, and every state has one fixed line. Beginners drop out partly because they feel they've failed, and in the one small study that tested it, feedback framed around losing did worse than feedback framed around gaining.
- **Done when:**
  - At least two voices live in `VoiceCopy`: the drill sergeant and an encouraging one, chosen in Profile.
  - The encouraging voice is the default for the beginner plans (F-23). Nobody's current voice changes.
  - The choice is used by Today, the notifications, the coach's note templates (F-19) and the Apple Intelligence prompt.
  - Tests cover it.

### F-23 · A first plan, and a way back
- **Status:** done (PR #87)
- **Size:** L   ·   **Merge:** auto
- **Problem:** The shortest plan assumes a runner who can already run 5 km: below that the plans start too high (week 1's long run is never under 40% of the plan's peak). Beginners quit mostly through injury, and only 27% finished a Couch-to-5K cohort, blaming injury, the feeling of failure and a progression that wouldn't bend; 64% of that cohort had run before. Runna put its beginner and return plans behind its subscription in June 2026, so a free, forgiving way in has few strong rivals on iPhone.
- **Defaults (the owner can change them here):**
  - Two more goals in the plan picker: **Start running** (to 30 minutes without a walk break) and **Back to running** (after a month or more away).
  - Three days a week. Sessions are by time, not distance: run and walk steps that lengthen week by week. No pace band: "a pace you can talk at".
  - Start running takes 9 weeks from 1-minute runs. Back to running starts from the longest run in Health in the last 90 days (from 1-minute runs when there is none) and takes as many weeks as that leaves. As built: it begins at the week whose running is at most half of that run, and leaves at least four weeks.
  - As built: two weeks or more without a run take the plan back a week for each week away.
  - Any week can be repeated, and the plan moves on when the week's three sessions are done, not when the calendar says so. A missed week is never called a failure.
  - Finishing offers the 5K plan, starting from what was just run.
- **Sub-items:**
  - **F-23a · Timed run–walk sessions** (M): the plan model and generator: a workout made of timed run and walk steps, the two progressions, repeat and advance, with tests.
  - **F-23b · Showing and sending them** (M): the picker, the Plan tab, Today, the pushes, the widget, and WorkoutKit steps by time (F-12).

### F-03 · The week, the month and the year in review
- **Status:** todo
- **Size:** M   ·   **Merge:** auto
- **Problem:** There's no weekly view of distance, runs and sessions done, and nothing for a month or a year. Strava made its yearly recap subscriber-only in December 2025 and Garmin tied its own to Connect+; both drew a backlash. The streak counts consecutive running days, which rewards skipping rest: runners interviewed about their streaks had run injured to keep the count.
- **Defaults (the owner can change them here):**
  - A streak day is a day the prescription was met: the run done, or the rest taken. Missing a prescribed run ends it; an extra run on a rest day doesn't.
  - A broken streak is never mentioned in a push.
- **Done when:**
  - A Sunday-evening push opens a summary sheet: distance, runs, sessions done of those planned, the week's run verdicts (F-19a) and the streak.
  - Month and year recaps are computed on the phone from Health and the ledger, and are free.
  - The summary and streak logic is pure and tested.

### F-04 · Plan adherence
- **Status:** todo
- **Size:** M   ·   **Merge:** auto
- **Problem:** Past plan weeks don't show how they went.
- **Where:** `TrainingPlanReconciler`, `WeekReview`, the ledger (F-18), `PlanTabView`, `TrainingPlanDetailView`.
- **Done when:**
  - Past weeks show "4/4 sessions · 92% of distance", from runs matched to plan days, with skipped and moved sessions (F-21b) named as such.
  - The matching is tested.

### F-31 · Other sports count
- **Status:** todo
- **Size:** M   ·   **Merge:** auto
- **Problem:** Runlark reads runs, and strength only to tick off a plan session. A 90-minute ride yesterday is invisible, so today's prescription pushes as if the runner had rested. 54% of Strava's users log two sports or more and 60.6% of surveyed runners lift weights. Garmin's users complain that its per-sport coaches don't combine; Runna plans no other sport at all.
- **Defaults (the owner can change them here):**
  - Every workout type is read (the workout permission already covers them) and shown in the week screen.
  - Another sport's workout of 45 minutes or more yesterday counts as activity yesterday: no skip, and no push above the baseline or the plan's easy distance today. The reasoning names it: "Yesterday's 90-minute ride counts: easy today."
  - It never ticks off a plan run.
  - No plans for other sports.
- **Done when:** `HealthKitService` and the snapshot carry other workouts; `DayPrescription` and `PushTargetEngine` take them, with tests; the week screen lists them.

### F-30 · Shoes
- **Status:** todo
- **Size:** M   ·   **Merge:** auto
- **Problem:** Runners track shoe mileage in Strava or Garmin, where the alert is an email set up on a website, or one default pair per activity type. A coach that knows the session can do better. In a cohort of 264 runners, those who rotated pairs had a 39% lower injury hazard (observational).
- **Defaults (the owner can change them here):**
  - Pairs are added in Profile: a name, a start date, a retire-at distance (700 km by default).
  - A run gets a pair by rule: a default pair for easy and long runs, one for quality sessions, one for races. Run detail can change it.
  - Profile shows each pair's distance and the weeks left at the current mileage. One notification at 90%.
- **Done when:** `shoes.json` in the App Group container (in `AppGroup.containerFiles`), the run-to-pair link in the ledger, a pure, tested assignment and projection, and the Profile and run detail rows.

### F-25 · A time goal, and a prediction that shows its range
- **Status:** todo
- **Size:** M   ·   **Merge:** auto
- **Problem:** The prediction is one time, from Riegel's formula with exponent 1.06 on the best run of the last 60 days. On 2,303 recreational runners that formula holds up to the half marathon and gives half of marathoners a time at least 10 minutes too fast. The goal has a distance and a date but no time, so the app can't say whether "under 1:50" is in reach. Runna's most criticised point is that an ambitious time makes every session too fast.
- **Defaults (the owner can change them here):**
  - The goal takes an optional target time.
  - The prediction is a range, wider with fewer runs behind it.
  - For the marathon the exponent follows the runner's weekly distance over the last 8 weeks: 1.06 at 65 km a week or more, 1.10 at 30 km or less, a straight line between.
  - The target is judged against the range and the improvement the prediction already projects to race day: in reach, ambitious, or out of reach this time.
  - Plan paces never come from the target, only from current fitness (F-17).
- **Done when:** the range and the verdict are pure and tested; Profile's prediction card and the plan's detail show them.

### F-07 · Pacing intelligence in the prediction
- **Status:** todo
- **Size:** M   ·   **Merge:** auto
- **Problem:** The per-kilometre fade analysis exists but doesn't feed the race prediction.
- **Where:** `PaceOffShared/PaceDecayAnalyser.swift`, `GoalPredictionService`.
- **Done when:**
  - A consistent late-run fade adjusts the projection, shown as one annotation on the prediction.
  - Tests cover it.

### F-24 · After the race
- **Status:** todo
- **Size:** M   ·   **Merge:** auto
- **Problem:** A plan ends on race day and then there is nothing. Today falls back to the daily target, which knows nothing of a marathon two days ago, and the Plan tab shows the picker. Activity that rose during a build-up falls back after the event.
- **Defaults (the owner can change them here):**
  - The plan appends a recovery block after the race: 1 week after a 5K or 10K, 2 after a half, 3 after a marathon. Rest on the first days (1, 1, 2, 3), then easy runs only, rising to about half the peak week. No hard session.
  - The race's result, read from Health, shows beside the prediction it beat or missed.
  - When the block ends, the Plan tab asks what's next: the next distance up, the same distance faster, or just keep running.
- **Done when:** generator tests for each goal; the Plan tab and Today show the block; the result card.

### F-32 · Strength that progresses
- **Status:** todo
- **Size:** M   ·   **Merge:** auto
- **Problem:** A strength session is the same exercise list from the first week to the taper, with no load guidance. Heavy loads (80% of one-rep maximum and up) and plyometrics improve running economy; lighter work doesn't. Fewer injuries are shown only for programmes that were supervised or done consistently, hip and core work among them.
- **Defaults (the owner can change them here):**
  - Three phases across a plan: learn the movements (more reps, light), build (fewer reps, heavy), keep (taper).
  - Medium and Aggressive plans add a short plyometric block (hops, bounds, skips) in the build phase.
  - Every session ends with a hip-and-core finisher.
  - The copy says strength improves running economy and may lower injury risk when done consistently. Nothing stronger.
- **Done when:** the generator's session templates by phase, with tests; the plan detail shows the phase and the load cue.

### F-27 · Training load, described
- **Status:** todo
- **Size:** M   ·   **Merge:** auto
- **Problem:** Runlark shows distance, so a week of hard sessions and a week of jogging look the same. Garmin, COROS and Polar set the last 7 days' load against the last 4 to 6 weeks, and Strava charges for its load calendar. The evidence doesn't support a load ratio as injury protection: the acute:chronic ratio failed that test, and in the BJSM 2025 cohort a higher ratio went with fewer injuries.
- **Defaults (the owner can change them here):**
  - A run's load is its minutes weighted by heart-rate zone (zone 1 ×1 to zone 5 ×5, F-15's zones), or minutes ×2 without heart rate. Other workouts count once F-31 exists.
  - Trends shows this week's load against the average of the four before: "A normal week", "A big week: 38% over your usual", "A light week".
  - No risk colour, and no advice derived from the ratio.
- **Done when:** the load and the comparison are pure and tested; Trends and the week screen show them; SPEC's scope note on load says the same.

### F-26 · HRV as a trend
- **Status:** todo
- **Size:** M   ·   **Merge:** auto
- **Problem:** Readiness compares one night's HRV with the 30-day baseline. Single Apple Watch readings carry about 29% error, and a reliable weekly figure needs 5 nights of 7. One low reading can turn the day yellow.
- **Defaults (the owner can change them here):**
  - The HRV signal is the mean of the last 7 days' readings when at least 5 days have one, against the 30-day baseline. With fewer, today's rule.
  - iOS 27 adds an RMSSD type, the measure the HRV-guided studies use. When the SDK that CI builds with has it, read it behind `#available`, keep its baseline apart from SDNN's (the two aren't comparable) and prefer it once it has 14 days.
- **Where:** `ReadinessEngine`, `HeartTrend`, `HealthKitService.fetchHRVSeries`.
- **Done when:** engine tests (one low night among normal ones stays green; five low nights turn yellow); the HRV screen draws the 7-day line; the readiness screen says which measure is in use.

### F-28 · Hills in the pace
- **Status:** todo
- **Size:** M   ·   **Merge:** auto
- **Problem:** A hilly easy run reads as slow and a downhill one as fast: the splits, the pacing headline and the run review (F-19a) judge raw pace. Strava and Garmin show a grade-adjusted pace.
- **Done when:**
  - A pure function gives each km's grade-adjusted pace from the elevation profile, using the published energy cost of running on a gradient (Minetti 2002: 3.40 J/kg/m on the flat, 1.73 at −20%, 18.93 at +45%).
  - Run detail's splits show it beside the pace when the run has elevation.
  - The run review compares the adjusted pace with the band.
  - Tests: flat, uphill, downhill and noisy elevation.

### F-29 · Years, not weeks
- **Status:** todo
- **Size:** M   ·   **Merge:** auto
- **Problem:** History reads one year of runs and Trends at most 12 weeks. There's no yearly total and no way to look at three years of training.
- **Done when:**
  - History pages back through every year Health holds, fetching older years when they're scrolled to, not at launch.
  - Trends' cards take 3 months, 1 year or all.
  - A year row shows distance, runs and the longest run.
- **Note (2026-12-26):** iPad has this already. `HealthKitService.fetchRunHistory` and `RunStatistics` do the reading and the ranges; the iPhone screens can use both.

### F-36 · A statistics widget on iPad
- **Status:** todo
- **Size:** M   ·   **Merge:** auto
- **Problem:** iPad shows statistics only, but the widget, the Control Center control and the Siri answers are still the iPhone's. On iPad they have no day to show and always say to open Runlark.
- **Done when:**
  - On iPad the widget shows this week's distance and the year so far, from numbers the app caches.
  - The control and the "Today's Run" and "Today's Readiness" phrases aren't offered on iPad, or say that the day is on the iPhone.

### F-33 · The same session on a treadmill
- **Status:** todo
- **Size:** S   ·   **Merge:** auto
- **Problem:** Plan paces are per km; a treadmill shows speed. On a belt a 1% incline matches the oxygen cost of running outdoors between 10.5 and 18 km/h.
- **Done when:** a plan workout's detail shows its blocks (F-12a) as speeds in the runner's unit (F-01), with "set 1% incline" for steady running; the conversion is tested.

### F-34 · Share cards
- **Status:** todo
- **Size:** M   ·   **Merge:** auto
- **Problem:** Nothing can be shared. A feed needs a server and puts a comparison in front of runners that some of them, the injured above all, feel as pressure. What the research supports is encouragement from people the runner knows.
- **Defaults (the owner can change them here):**
  - A card is drawn on the phone for a run, a week, a new best and a finished plan: distance, pace, the verdict, the brand track.
  - The route shows as a shape without a map, with its first and last 200 m left out, so a card never gives away a home address.
  - It goes out through the share sheet. Nothing is uploaded by us.
- **Done when:** the cards render from the ledger and Health in Light and Dark Mode; the route trimming is a pure, tested function.

### F-06 · Haptics
- **Status:** todo
- **Size:** S   ·   **Merge:** auto
- **Problem:** No haptic feedback anywhere (PRD §11).
- **Done when:** `sensoryFeedback` fires on target hit, plan selected and onboarding complete.

---

## Step 3 · Completeness: race day, and new ground

### F-35 · Race day
- **Status:** todo
- **Size:** L   ·   **Merge:** auto
- **Problem:** Race day is one push and a line in the plan. Apple's Pacer gives a flat target pace; Garmin's PacePro gives each stretch of a course its own. In four million marathon results 28% of men and 17% of women hit the wall, and runners who ran the first half above 94% of their critical speed were more likely to slow by over 25% in the second. Apple Watch has no fuelling reminder.
- **Sub-items:**
  - **F-35a · A pacing plan for the course** (M): the runner imports the race's GPX from Files or the share sheet. A pure function cuts it into stretches by gradient and gives each a pace (F-28's cost curve) so that they add up to the goal time, with a first half no faster than even effort. Shown as a table, and sent to the watch as steps (F-12).
  - **F-35b · Fuel for long runs and the race** (M): from the planned duration: up to 60 g of carbohydrate an hour for 2 to 3 hours, up to 90 g an hour beyond that, from glucose and fructose together. 120 g isn't shown to be better. Long runs over 90 minutes and the race plan carry the line. No calorie tracking.
  - **F-35c · Race week** (M): the week before the race, the evening push asks for an earlier night (more sleep is one of the two sleep measures shown to help athletes), and the race-day push carries the plan: start time, the first stretch's pace, the fuel.

### Parked

Ideas the research raised that aren't worth a slot yet. Each needs a reason to come back.

- **A Hyrox goal, the running half.** Over 1.5 million took part in the 2025/26 season and running is about half the race time. Runlark could offer repeats at threshold between strength stations; a real Hyrox plan needs station work it has no way to coach.
- **Fuel and cadence cues during the run.** Both need a workout session of our own (D-10).
- **A personal heat response** from the temperature and heart rate of past runs. Plausible, untested.
- **Air quality.** WeatherKit has no such data set.
- **Symptom tags for the menstrual cycle** on the morning question (F-20). The evidence supports adjusting to how the runner feels, which F-20 already does, and doesn't support plans by cycle phase.

---

## Needs a decision (the loop never starts these)

D-04 (Live Activity) is now part of D-10, and D-05 (buddy pairing) is D-09.

### D-01 · Apple Watch: fix or hide
- **Status:** decided (owner, 2026-12-26): the watch app stays, and is rewritten (PR #82).
- **What was wrong:** the App Group doesn't sync between phone and watch, so a real watch always showed "—"; the post-run screen never appeared; cadence was always empty.
- **What replaced it:** the phone sends the day through WatchConnectivity (`WatchDay`), and the watch records the run with its route, shows the plan's steps, ends in a summary and has complications. F-12 stays as it is, for runners who prefer Apple's Workout app.

### D-02 · Is Sign in with Apple optional?
- **Status:** done (PR #81): optional, by the owner's go-ahead of 2026-12-26
- **Problem:** CLAUDE.md and SPEC say it's optional, but the code has no way past it, and the next screen says "No accounts".
- **Options:** add a "Continue without an account" path, or make the docs say it's required.
- **Recommendation (2026-11-12):** optional. App Review expects an app without significant account-based features to work without a login, and nothing in Runlark uses the account.

### D-03 · Legal text and privacy URL
- **Status:** decision (a draft is in the app and on nextcute.com/pace-off/ since 2026-12-31; the owner says whether counsel reads it)
- **Problem:** The Legal screen showed "Placeholder copy", and App Store submission needs a privacy policy URL. An app that uses HealthKit must have a privacy policy.
- **Options:** counsel-reviewed text, or the draft as it is. The public addresses are `https://nextcute.com/pace-off/privacy.html` and `https://nextcute.com/pace-off/` (support), in the nextcute-website repository.

### D-06 · Does a run yesterday count as a skip for the target?
- **Status:** decision
- **Problem:** `PushTargetEngine` reads `daysSinceLastRun` as skipped days. So a run yesterday (gap 1) gets the one-skip +5% and the firm tone, and two missed days (gap 3) already reset to a restart. The PRD § 7 rules table, its § 7.3 worked example (two skipped days: +12%, aggressive) and the § 8.2 copy library ("Streak day 1 (yesterday ran)" vs "1 day skipped") count skips as missed days. The voice line follows that reading since R-02.
- **Options:** shift the engine by one (a run yesterday is no skip; +5% after one missed day, +12% after two, restart after three or more), which changes targets for every runner. Or keep the engine and make the PRD match it.

### D-07 · Rebuild saved plans when the generator changes?
- **Status:** decision
- **Problem:** An active plan is saved in full in `training-plan.json`. The background retune only re-paces it and never rebuilds distances. Generator fixes (R-06's 10% ramp, and later R-05, R-07, R-08) therefore reach a runner only when they choose a plan again. A race-date plan picked before R-06 keeps its +43% week.
- **Options:**
  - Rebuild the remaining weeks of an active plan built by an older generator, keeping completed weeks as they were. This needs a generator version stored on the plan.
  - Offer the rebuild with a prompt on the Plan tab.
  - Leave saved plans alone.
- **Recommendation (2026-11-12):** offer it, with F-21a's preview. Never rebuild silently.

### D-08 · Keep the plan and settings when the app is reinstalled
- **Status:** decision
- **Problem:** Profile, plan, shoes and the ledger live only in the App Group container. A new phone restored from a backup keeps them; deleting the app loses them.
- **Options:**
  - Nothing: the iPhone's own backup covers a new phone.
  - iCloud key-value store (1 MB, an entitlement and nothing else) for profile, goal, settings and the active plan.
  - A private CloudKit database with `CKSyncEngine`.
- **The rule either way:** nothing read from HealthKit, and nothing derived from it, goes to iCloud. App Review Guideline 5.1.3(ii) forbids storing personal health information there, and Apple hasn't said where that line runs (`ARCHITECTURE.md`, "The iCloud rule").
- **Recommendation (2026-11-12):** nothing for now. The key-value store when runners ask for it.

### D-09 · A private circle: a running buddy, a small group
- **Status:** decision
- **Problem:** Encouragement from people a runner knows is among the most useful social features in the research, and competing with strangers among the weakest. SPEC's buddy proposals (B and C) need CloudKit.
- **Options:** `CKShare` (up to 100 people, each with iCloud) for counts only, such as runs done of those planned this week; Game Center challenges and leaderboards among friends (OS 26 and later); or share cards alone (F-34).
- **Open with Apple:** whether even a count of runs is "personal health information" under Guideline 5.1.3(ii), and whether App Review accepts Game Center in a fitness app. Book an App Review consultation before building.
- **Recommendation (2026-11-12):** after the first release. Share cards cover sharing until then.

### D-10 · Recording a run in Runlark
- **Status:** decision
- **Problem:** Runlark does nothing during the run. Recording on iPhone, a Live Activity on the Lock Screen (the old D-04) and audio cues that know the plan would fill that, and would reverse the PRD, which leaves the run to Apple's apps.
- **For:** 72% of Strava's users recorded with a phone in 2025. Since iOS 26 a workout session runs on iPhone with a Live Activity. Cues that know the plan ("this rep is 6 seconds faster than threshold") need a session of our own, because Workout Buddy can't be driven; reviewers find Workout Buddy pleasant and shallow.
- **Against:** GPS, battery, pause and crash recovery are a large surface for one developer, and F-12 already serves Apple Watch owners.
- **Recommendation (2026-11-12):** decide after F-12 has been in use for a few weeks.

### D-11 · Price
- **Status:** decision
- **Problem:** No pricing decision exists. StoreKit 2 verifies purchases on the device, so neither a one-time purchase nor a subscription needs a server.
- **What the research shows:** the median yearly app subscription renews at 25%; 66.9% of US adults have wanted to cancel one; every paywall added later drew a backlash; one-time purchases are rare among fitness apps; no survey of what runners would pay was found.
- **Options:** free; a free core with a one-time unlock; a subscription.
- **Recommendation (2026-11-12):** launch free, say that what is free stays free, and decide on a one-time supporter unlock after launch.

### D-12 · Change the plan in a sentence
- **Status:** decision
- **Problem:** The second Apple Intelligence feature. "I'm away Thursday to Sunday, next week only three runs fit" becomes a typed command (skip, move, pause, with dates) through the on-device model's guided generation; the plan's own rules check it; the runner sees a preview and confirms. One field and one answer, not a conversation, but close to the chat surface `CLAUDE.md` rules out.
- **Needs:** F-21.
- **Recommendation (2026-11-12):** yes, after F-21, in English first.

### D-13 · A longer review on Private Cloud Compute
- **Status:** decision
- **Problem:** The third Apple Intelligence feature: a weekly or end-of-block review with a 32,000-token window on Apple's Private Cloud Compute (iOS 27). The text leaves the phone for Apple's servers, each runner has a daily quota, availability in the EU is unknown, and Apple doesn't say whether text derived from HealthKit may be sent under the licence's health clause.
- **Recommendation (2026-11-12):** not now. Ask Apple the licence question first.

### D-14 · Runners with a Garmin, COROS or Polar watch, and Android
- **Status:** decision
- **Problem:** These watches write workouts to Apple Health without the route or with sparse heart rate, and without HRV. Their owners get weekly distance and plan completion from Runlark, and no map, splits or readiness. Garmin's developer programme takes organisations only and delivers to an HTTPS endpoint, which is a server. Android can't be reached at all.
- **Options:** say so in onboarding and serve them with what Health has; add a FIT or GPX import from the share sheet (no server; untried); or build a backend for Garmin's API (`ARCHITECTURE.md`, Ring 3).
- **Recommendation (2026-11-12):** the first now, the import when runners ask, the backend only with evidence of demand.

### D-15 · Marathon long runs and marathon-pace sessions
- **Status:** decision
- **Problem:** The marathon long run peaks at 20.3 / 23.7 / 27.6 km (Easy / Medium / Aggressive), set by R-05's cap on the long run's share of the week, and no plan uses the marathon-pace or tempo sessions the model already has (`WorkoutKind.marathonPace`, `.tempo`). An Easy-tier runner meets the last 22 km for the first time in the race. R-05 capped the share because that was the load rule then. R-11's rule is the one the evidence supports, and under it a long run can grow step by step.
- **Options:**
  - Keep the plans as they are.
  - Let marathon long runs build by at most 10% a step from the runner's longest run, with every fourth week cut back, to 28 / 30 / 32 km and never past 3 hours at the slow end of the easy band; the week grows by the difference, within the 10% weekly ramp. Medium and Aggressive run the last third of every second long run at marathon pace from mid-plan.
- **Evidence:** the research found nothing on whether today's peaks are enough. The numbers in the second option follow common marathon plans (Higdon 32 km, Pfitzinger 32–35 km, Hansons 26 km), not a study. A coach's review of the templates would be worth having.
- **Recommendation (2026-11-12):** the second option, after R-11 and F-21a.

---

## Not building

What the research says to leave out, so the question doesn't come back each month.

- **A public feed, clubs, segments and leaderboards among strangers.** They need a server, moderation and anti-cheat, and Strava owns the field: 58.3% of surveyed runners use it.
- **Strava integration.** Since June 2026 its API stops a self-service app at ten athletes, bans AI use of the data and shows a runner's data only to that runner. Runs reach Strava from the app that recorded them.
- **Routes by popularity and heatmaps.** They need other runners' data on a server. Apple Maps' custom routes are free and work offline on the watch.
- **Plans for triathlon, cycling or swimming.** No running-first app plans them, and nothing shows runners need them from a running coach. Other sports count toward the day instead (F-31).
- **Plans by menstrual-cycle phase.** The best meta-analysis finds a trivial effect on low-quality evidence.
- **Continuous glucose data.** There is no agreed reading of it for athletes without diabetes.
- **The acute:chronic load ratio as a safety gauge.** It failed that test (F-27 describes load instead).
- **Form targets** for ground contact time or vertical oscillation. Only a cadence cue is defensible, and it needs D-10.
- **A race catalogue.** It is a server-side database. The runner enters the race.
- **A third-party cloud LLM.** It needs a server for the key, explicit permission and a new privacy label, and the on-device model is free.

---

## Earlier · The owner's request of 2026-11-08

Requests the owner put ahead of the waves on 2026-11-08, in their order. All but F-10b are done; F-12 to F-16, picked from Claude's suggestions then, are now in Step 1, and F-10 is in Step 2.

0. **First, every remaining fix** (owner, 2026-11-08: "csináld meg az összes javítást loop-ban, nem kell approval"). Wave 1's R-05 and R-07b, Wave 2's Q-02 to Q-11, then R-05b and Q-12 (found in R-05b). The two blocked calls were Claude's to make; each item records the decision and the owner can reverse it.
1. The app in TestFlight (T-01).
2. Every card on Today opens a detail screen (F-09).
3. A morning weather check that says what to run and when (F-10).
4. Kettlebell or free-weight cross training in the plan (F-11).
5. From Claude's suggestions, picked by the owner: F-12 to F-16.

### T-01 · The app in TestFlight
- **Status:** done (PR #33); uploads start once the owner's part below is done
- **Size:** S   ·   **Merge:** auto
- **Problem:** The owner wants every merged change on their phone through TestFlight, without building it by hand.
- **Where:** `.github/workflows/testflight.yml`, `ci/ExportOptions.plist`, `PaceOff/Info.plist` (export compliance), README "TestFlight".
- **Done when:**
  - Every push to `main`, and a manual run, archives the app with automatic cloud signing through an App Store Connect API key and uploads it to TestFlight. The build number is the workflow's run number.
  - Without the key the job still builds Release for a device, so a Release-only compile error shows on `main`, and skips the upload with a notice.
  - The README lists the owner's part: the App ID and App Store Connect app record, the API key with the Admin role, and the three repository secrets.
- **Owner's part:** see README "TestFlight". Until it's done, uploads are skipped.

### F-09a · HRV and Resting HR detail screens
- **Status:** done (PR #29)
- **Size:** M   ·   **Merge:** auto
- **Problem:** The HRV and Resting HR cards on Today are dead ends: no history, no baseline, nothing on how they feed readiness.
- **Where:** `TodayView` (`recoverySection`); `VO2MaxDetailView` (the pattern to follow); `HealthKitService.fetchHRVSeries` / `fetchRestingHeartRate`; `ReadinessEngine` (baselines and thresholds).
- **Done when:**
  - Tapping either card opens its detail screen, and the card shows a chevron.
  - Each screen shows the latest value against the baseline readiness uses (30-day HRV, 14-day resting HR), a chart with Week / Month / 3 Months ranges with the baseline marked, and what the number means and how Runlark uses it.
  - The numbers come from a pure, tested function in `PaceOffShared` that agrees with `ReadinessEngine`.
  - Empty and short-history states read sensibly.

### F-09b · Last run opens the whole workout
- **Status:** done (PR #30)
- **Size:** M   ·   **Merge:** auto
- **Problem:** The Last run card has no detail. Today's run opens `RunDetailView`, but that shows only part of what Health records for a workout.
- **Where:** `TodayView` (Last run card); `RunDetailView`; `HealthKitService` (`toRunRecord`, `fetchRunLocations`, `fetchHeartRateSamples`); `RunRecord`.
- **Done when:**
  - Tapping Last run opens that run's detail (and the card shows a chevron).
  - The detail shows everything Health holds for the workout: start and end time, duration, distance, average pace and speed, heart rate (average, maximum, minimum) with a chart over time, energy, elevation gain with a profile, splits per km with pace and heart rate, cadence and steps, running dynamics (power, stride, vertical oscillation, ground contact), and weather and indoor/outdoor when recorded.
  - A field Health didn't record is left out, not shown as a dash.

### F-09c · Last 7 days opens the week
- **Status:** done (PR #31)
- **Size:** M   ·   **Merge:** auto
- **Problem:** The Last 7 days card has no detail.
- **Decision (owner left it open, 2026-11-08):** a week screen rather than a jump to the Plan tab, because it works without a plan too, where the Plan tab would only offer to pick one. With a plan active it shows the plan beside the runs and links to the Plan tab.
- **Where:** `TodayView`; `TodayViewModel.weekDistances`; `TrainingPlanReconciler`; `RootView` (switching to the Plan tab); `RunDetailView`.
- **Done when:**
  - Tapping the card opens a screen with each of the last seven days: its runs (each opens its detail) or rest, and the week's total and streak.
  - With a plan active, each day shows its plan workout and whether a run covered it, the week's total against the plan's, and a button to the Plan tab.
  - The day-by-day matching is a pure, tested function; it shares the completion rule with `TrainingPlanReconciler` (F-04 can reuse it for past weeks).

### F-09d · Readiness explains itself
- **Status:** done (PR #32)
- **Size:** S   ·   **Merge:** auto
- **Problem:** Not in the owner's list, but "every card" covers it: the Readiness card says Ready / Ease off / Rest without what it compared.
- **Where:** `TodayView` (`readinessCard`); `ReadinessEngine`; the F-09a screens.
- **Done when:** tapping it opens a screen with today's HRV and resting HR against their baselines, the thresholds that set the colour, and links to the two F-09a screens.

### F-11 · Cross training: kettlebell or free weights in the plan
- **Status:** done (F-11a PR #49, F-11b PR #50, F-11c PR #51)
- **Size:** L   ·   **Merge:** see the sub-items
- **Problem:** The plan is running only, and the owner wants strength work in it, choosing kettlebell or free weights.
- **Defaults (the owner can change them here):**
  - The plan picker gets "Cross training: None / Kettlebell / Free weights", None by default; a saved plan without it decodes as None.
  - Sessions a week: Easy 1, Medium 2, Aggressive 2.
  - A session goes on a day without a run, never the day before the long run or a quality session, never two days in a row, and at least one full rest day stays in the week. When the week has no such day, it pairs with an easy run.
  - A session is about 30–40 minutes of full-body, running-specific work:
    - Kettlebell: swings, goblet squats, single-leg deadlifts, lunges, presses, carries.
    - Free weights: squats, Romanian deadlifts, split squats, step-ups, calf raises, rows, core.
  - Sessions ease off in the taper, and race week has none.
  - A strength-only day is a rest day for running: no run push, and the morning push names the session.
  - A strength workout recorded in Health that day ticks the session off.
- **Sub-items:**
  - **F-11a · Plan model and generator** (M, `auto`), **done (PR #49)**: the cross-training choice on `TrainingPlanInputs` and `TrainingPlan` (`crossTraining`), a day's session (`TrainingDay.strength`), placement, session templates and the taper, all in `TrainingPlanGenerator` with tests.
  - **F-11b · Showing it** (M, `auto`), **done (PR #50)**: the picker option, the Plan tab and plan detail rows, Today's plan line, the push text and the widget.
  - **F-11c · Done from Health** (M, `auto`), **done (PR #51)**: `HealthKitService` reads strength workouts (traditional and functional strength training; workouts are already readable, so no new permission) and `TrainingPlanReconciler` ticks the session off. With that, two things F-11b left open: the widget dot stays green on a strength-only day only once the session is done, and on a run day with strength, finishing the run leaves an afternoon reminder for the session until it's logged.
- **Decisions (Claude, 2026-11-10, F-11a; the owner can reverse them):**
  - A session is an optional `TrainingDay.strength` beside the day's run, not a `WorkoutKind.strength`: a day has one workout, and a session paired with an easy run needs both on the same day. A strength-only day stays a `.rest` run day, so the push, completion and widget logic for runs is unchanged.
  - The Aggressive week has two sessions as asked, but its rest and easy days all sit before a quality session or the long run but one. So the second session follows a quality session ("hard days hard"), never the day before one: with the long run on Sunday, Tuesday after the threshold session, and Friday. The other way out would be one session for Aggressive.

---

## Earlier · Wave 1 · Fixes (critical)

These told the runner the wrong thing or prescribed too much load. All done.

### R-01 · Notifications repeat one day's content
- **Status:** done (PR #19)
- **Size:** M   ·   **Merge:** auto
- **Problem:** The three daily pushes use repeating calendar triggers, but their text is that day's target and workout. If the app isn't opened, the same text comes for days, and the pushes keep coming after sign-out. The evening "Last call" fires on every evening without a run today, not only after a skipped day.
- **Where:** `PaceOff/Services/NotificationScheduler.swift` (`schedule(id:hour:minute:…)` builds `UNCalendarNotificationTrigger(…, repeats: true)`; the evening condition in `scheduleDailyPushes`); `ProfileStore.signOut()`.
- **Done when:**
  - Each push is a one-shot for today's date. Slots that have already passed today are not scheduled. The foreground refresh and the background task reschedule them.
  - Sign-out removes all pending and delivered Runlark notifications.
  - "Last call" fires only when at least one day this week was skipped, as the Profile copy promises.
  - The slot decision (which pushes, at which times, with which text) is a pure function in `PaceOffShared` with unit tests.

### R-02 · "You skipped yesterday" to runners who ran
- **Status:** done (PR #20)
- **Size:** S   ·   **Merge:** auto
- **Problem:** The voice line treats "ran yesterday" as a skip, so a daily runner gets "You skipped yesterday" every morning. It also ignores recovery and red days: next to a RECOVERY badge it says the run is mandatory. On day 7 of a streak it says "Day 8".
- **Where:** `PaceOffShared/VoiceCopy.swift` (`todayCard`, the `switch target.daysSinceLastRun`); compare with how `PushTargetEngine` counts `daysSinceLastRun`.
- **Done when:**
  - Copy matches the engine's meaning of `daysSinceLastRun`.
  - Ran yesterday is never called a skip.
  - Recovery tone and red readiness get rest-appropriate copy.
  - The streak day number is right.
  - New `VoiceCopyTests` cover each case.

### R-03 · Locked-phone background refresh overwrites good data with empty
- **Status:** done (PR #21)
- **Size:** M   ·   **Merge:** auto
- **Problem:** At night on a locked phone, HealthKit reads fail or come back empty, and the sync saves that empty result over the good cache. The next target is then a restart day, and a false "Training plan retuned" push goes out.
- **Where:** `HealthKitService.syncAll()` (saves the snapshot); `BackgroundRefreshService`; `HealthDataCache`.
- **Done when:**
  - When protected data is unavailable, or a read fails or returns nothing while the cache has data, the cache is kept, and no retune or plan notification is sent from that run.
  - The accept-or-keep rule is a pure function with tests in `HealthDataCacheTests`.

### R-04 · The daily target escapes its bounds
- **Status:** done (PR #22)
- **Size:** S   ·   **Merge:** auto
- **Problem:**
  - A restart day has no upper limit: with a 5 km baseline it can still come out at 21 km.
  - Rounding up for display breaks the other limits too. A red day shows 4 km instead of 3, and the 1.4× ceiling shows as 1.5×.
- **Where:** `PaceOffShared/PushTargetEngine.swift` (restart branch; the hard-ceiling step skips `.restart`); `RunTarget.displayedDistanceKm` (`ceil`).
- **Done when:**
  - Restart days are capped.
  - The displayed whole-km value never exceeds the cap that produced it, whether that's the red-day 0.6×, the ceiling, or the restart cap.
  - The "target hit" comparison still uses the displayed value.
  - `PushTargetEngineTests` cover a 5 km-baseline restart, a red day and a ceiling-clamped day.

### R-05 · Easy marathon plan: long run is most of the week
- **Status:** done (PR #34)
- **Size:** M   ·   **Merge:** auto
- **Problem:** In the Easy marathon plan, the long run is 82% of weekly distance, already 25.9 km in week 1, even for a beginner.
- **Decision (Claude, 2026-11-08, on the owner's "nem kell approval"):** option (a). A 30% cap can't hold as the plans are built: three runs a week put the long run at a third at least, and the 37 km marathon long run needs a 123 km week. So the cap fits the run count, 45% with three runs, 35% with four, 30% with five, and the long run is cut to it. What it gives up goes to the easy runs, so no week gets bigger: weekly volume is the load the plan was already prescribing. Marathon long runs now peak at 20.3 / 22.3 / 25.5 km, the half's at 15.8 / 18.0 / 21.3 km, the Easy 10K's at 12.6 km; 5K and the other 10K tiers keep theirs. The options were (b) keep the long runs and raise weekly volume or runs per week, or (c) another rule; the owner can switch to either here.
- **Where:** `PaceOffShared/TrainingPlanGenerator.swift` (week templates, long-run share).
- **Done when:**
  - The long run is at most its run count's share of the week (45% with three runs, 35% with four, 30% with five), in every tier and goal, every week but the race's.
  - The week-1 long run scales from current fitness: at most 10% past the runner's longest run of the last four weeks, never under 40% of the peak, 70% as before when nothing is known.
  - Tests assert both for every goal × tier.

### R-06 · Race-date plans jump in volume
- **Status:** done (PR #24)
- **Size:** S   ·   **Merge:** auto
- **Problem:** When a race date shortens the plan, week 2 is +43% on week 1.
- **Where:** `TrainingPlanGenerator.planWeeks(for:goalDate:)` and the volume ramp.
- **Done when:**
  - Week-over-week distance rises by at most about 10%, cutback weeks excepted, including in compressed plans.
  - Tests cover goal dates from 4 to 20 weeks out.

### R-07a · Race day in the plan
- **Status:** done (PR #25)
- **Size:** M   ·   **Merge:** auto
- **Problem:** On race day the plan prescribes a 6 km long run, with intervals two days later.
- **Where:** `TrainingPlanGenerator`; `WorkoutKind`; how the Plan tab, Today and notifications show the day.
- **Done when:**
  - A goal date inside the plan appears in it as the race.
  - The days before it taper, and the days after it are rest or easy.
  - The Plan tab, Today's plan line and the notifications name it as race day.
  - Tests cover it.

### R-07b · A race further out than the plan
- **Status:** done (PR #35)
- **Decision (Claude, 2026-11-08, on the owner's "nem kell approval"):** option (a), start the plan later so it ends on race day. It's how race plans usually work, it keeps the plan's length the one the goal needs, and the weeks before it aren't empty: Today's daily target keeps the runner going. (b) base-building weeks before the build would make a plan of any length, up to a year; the owner can switch to it here.
- **Size:** S   ·   **Merge:** auto
- **Problem:** The goal date is the race only when the plan's weeks can reach it (R-07a). A closer race ends the plan; a farther one doesn't.
- **Where:** `TrainingPlanGenerator.generate` (`raceDay`, `start`), `planWeeks(for:goalDate:today:)`; `PlanTabView` before a plan starts.
- **Done when:**
  - For any future race date, the plan has the race on its date.
  - If the plan starts later, the Plan tab says when.

### R-05b · The run before the long run is nearly as long as it
- **Status:** done (PR #46)
- **Size:** M   ·   **Merge:** auto
- **Problem:** R-05 moved the long run's cut into the two easy runs, so the Medium and Aggressive marathon's easy runs peak at 16.7 and 20.3 km against long runs of 22.3 and 25.5 km. One of them is the day before the long run: a 20 km Saturday, then 25.5 km on Sunday. The weekend is still lighter than before R-05 (45.8 km against 51.5), so it waits behind Wave 2. Found in R-05's review.
- **Why not just cap the easy runs:** with the quality sessions at today's fixed 8–10 km, capping the day-before run at 60% and the other at 80% of the long run, while the long run keeps its share, forces the long run down to about 20 km for the Aggressive marathon and 17.5 km for the Medium, and the peak week from 85 to 68 km. The quality sessions are what's short: marathoners run longer threshold and interval sessions.
- **Where:** `TrainingPlanGenerator` (`thresholdMeters`, `intervalMeters`, session notes, `peakRuns`, `buildWeek` / `materialise`: distances are per kind today, not per slot).
- **Done when:**
  - Half and marathon quality sessions are longer, with notes that add up to their distance: about 11 / 10 km for the half's threshold / intervals and 14 / 12 km for the marathon's (Aggressive; Medium's single session 12 km for the marathon, 9 for the half).
  - The easy run on the day before the long run is at most 60% of that week's long run; the other easy run takes what it gives up, up to 80% of the long run. With the longer sessions nothing needs dropping in the marathon and half tiers; if anything still doesn't fit, it's dropped, and no week grows.
  - R-05's share cap still holds; 5K and 10K plans, already within these limits, don't change.
  - Tests cover every goal × tier, and long-run days other than Sunday.
  - Also: a plan too short to build from a low week 1 toward race distance (a beginner's marathon eight weeks out peaks near 12 km) says so on the plan's detail screen.
- **Decision (Claude, 2026-11-08; the owner can reverse it):** "5K and 10K plans, already within these limits" was wrong: their easy runs are 74–100% of the long run (a 10 km Saturday before a 10 km Sunday in the Aggressive 5K). Their long runs are 8–16 km, where an easy run near that length the day before is no load problem, so the 60/80 rule applies to the half and the marathon only and 5K/10K plans don't change. To reverse it, drop the goal check in `TrainingPlanGenerator.peakRuns`: the 5K/10K weeks then lose up to 6 km.

### R-08 · Slow runners get paces that are too fast
- **Status:** done (PR #26)
- **Size:** S   ·   **Merge:** auto
- **Problem:** Below VDOT 25 the generator falls back to the beginner default of 38, so it prescribes paces far faster than the runner can hold.
- **Where:** `TrainingPlanGenerator` (`beginnerVDOTFallback` and the VDOT source order); `VDOTCalculator` validity range.
- **Done when:**
  - A measured VDOT below 25 is used as is, clamped only to the formula's valid range.
  - The fallback applies only when there's no measurement at all.
  - Tests cover VDOT 20, 25 and 38.

### R-09 · The widget shows stale data
- **Status:** done (PR #27)
- **Size:** S   ·   **Merge:** auto
- **Problem:** The app never asks WidgetKit to reload, so after a run the widget can stay red for up to an hour. After midnight it shows yesterday's target with a green dot.
- **Where:** nothing calls `WidgetCenter.shared.reloadAllTimelines()`; `TodayViewModel.refresh()`, `BackgroundRefreshService`, `PaceOffWidget.swift` (`PaceOffProvider`).
- **Done when:**
  - The app reloads timelines after writing the target or plan status.
  - The widget timeline has an entry at the next midnight.
  - A target computed on an earlier day renders as "Open Runlark" with a neutral dot, not as today's, and its voice line ("Run logged. Recover and go again tomorrow.") isn't shown the next day.

---

## Earlier · Wave 2 · Quality

All done.

### Q-01 · Notification "Not now" asks for permission anyway
- **Status:** done (PR #28)
- **Size:** S   ·   **Merge:** auto
- **Problem:** On the onboarding notifications step, "Not now" triggers the same system prompt as "Allow".
- **Where:** `PaceOff/Views/Onboarding/OnboardingFlow.swift` (`secondaryTitle: "Not now"`, `onSecondary: { … onAllow() }`).
- **Done when:** "Not now" moves on without requesting authorization, and the app still works without it.

### Q-02 · Sign in asks for an email it never uses
- **Status:** done (PR #36)
- **Size:** S   ·   **Merge:** auto
- **Problem:** Sign in with Apple requests the email scope, but nothing uses it.
- **Where:** `PaceOff/Views/AuthGateView.swift` (`requestedScopes = [.fullName, .email]`).
- **Done when:** only `.fullName` is requested, and nothing reads an email.

### Q-03 · No empty state for a new runner
- **Status:** done (PR #37)
- **Size:** M   ·   **Merge:** auto
- **Problem:** With no runs, or with Health access denied, Today shows a 3 km restart target and a skip count, and the evening "Last call" fires.
- **Where:** `TodayViewModel`, `TodayView`, `PushTargetEngine` with zero runs, `NotificationScheduler`.
- **Done when:**
  - With no runs, Today shows a first-run card: what Runlark needs and how to log a first run, with a link to Health settings when access is denied.
  - There is no target and no pushes until there is data.
  - Tests cover the engine's no-data case.

### Q-04 · The PB isn't tied to a distance
- **Status:** done (PR #38)
- **Size:** M   ·   **Merge:** auto
- **Problem:** When the goal changes, the old PB stays, so a 10K time is used as a half-marathon time in the prediction and the plan paces.
- **Where:** `UserProfile.personalBest`, `ProfileStore`, `GoalPredictionService`, `TrainingPlanGenerator` inputs, `ProfileEditView`.
- **Done when:**
  - A PB stores its distance. A stored PB without one is migrated as the current goal's.
  - A PB for another distance is converted through VDOT, never used raw.
  - Tests cover the conversion and the migration.

### Q-05 · VO₂ max explanation is backwards, and the trend is noisy
- **Status:** done (PR #39)
- **Size:** M   ·   **Merge:** auto
- **Problem:**
  - The detail page says the opposite of what the engine does.
  - A 0.3 wobble between two readings counts as a falling trend and triggers an aggressive day.
- **Where:** `PaceOff/Views/VO2MaxDetailView.swift` (copy, `trendLabel`); `PushTargetEngine` (VO₂ slope).
- **Done when:**
  - The slope needs at least 3 readings over at least 14 days and a change beyond normal noise before it moves the target.
  - The detail copy describes what the engine actually does.
  - Tests cover the noise case.

### Q-06 · Notification settings don't match what fires
- **Status:** done (PR #40)
- **Size:** M   ·   **Merge:** auto
- **Problem:**
  - The afternoon time shows :00, but the push fires at :30.
  - There's no on/off switch, although onboarding promises one.
  - A changed time only applies after the next refresh.
- **Where:** `ProfileView` (`notificationRow`), `NotificationScheduler`, `AppGroup.Keys`.
- **Done when:**
  - The times shown are the times scheduled.
  - An on/off toggle is stored in App Group defaults and respected everywhere.
  - Changing a time or the toggle reschedules immediately.
  - Turning the toggle on when iOS was never asked ("Not now" in onboarding, Q-01) requests permission then.

### Q-07 · Runlark doesn't notice a finished run
- **Status:** done (PR #41)
- **Size:** M   ·   **Merge:** auto
- **Problem:** The Health observer is never started, so the afternoon reminder still fires after a run until the app is opened. The background task also doesn't end cleanly when it expires.
- **Where:** `HealthKitService.startObservingVO2Max` is defined but never called; there's no workout observer; `BackgroundRefreshService` has no `expirationHandler`. The background-delivery entitlement is already in `PaceOff.entitlements`.
- **Done when:**
  - Observers on workouts and VO₂ max start at launch with background delivery.
  - When an observer fires, the app re-syncs, reschedules the pushes and reloads the widget.
  - The BG task cancels its work and completes in its expiration handler.

### Q-08 · Delete my data, and a complete sign-out
- **Status:** done (PR #42)
- **Size:** M   ·   **Merge:** auto
- **Problem:** SPEC promises "delete my data", but it doesn't exist. Sign-out leaves the widget data, scheduled notifications and settings behind.
- **Where:** `ProfileStore.signOut()`, `ProfileView`, `AppGroup`, `NotificationScheduler`, the widget.
- **Done when:**
  - Profile has "Delete my data". It clears every App Group key and container file, cancels notifications, reloads the widget and returns to the start.
  - Sign-out does the same.
  - SPEC § E matches.

### Q-09 · Profile repeats itself; Trends has no empty states
- **Status:** done (PR #43)
- **Size:** S   ·   **Merge:** auto
- **Problem:**
  - Profile shows the goal three times and the PB twice, and its prediction goes stale.
  - Trends cards show blank charts without data.
- **Where:** `PaceOff/Views/ProfileView.swift`, `PaceOff/Views/TrendsView.swift`.
- **Done when:**
  - Each fact appears once on Profile.
  - The prediction refreshes when the Health cache updates.
  - Each Trends card has an empty state.

### Q-10 · Dynamic Type, VoiceOver and Reduce Motion
- **Status:** done (PR #44)
- **Size:** M   ·   **Merge:** auto
- **Problem:**
  - About 30 fixed font sizes, the Today hero among them, ignore the text-size setting.
  - Some icon-only buttons have no VoiceOver label.
  - Animations outside the splash ignore Reduce Motion.
- **Where:** `grep -rn "size: [0-9]" PaceOff/Views`; icon-only `Button`s; `withAnimation` / `.symbolEffect` uses.
- **Done when:**
  - Fixed sizes become text styles or `@ScaledMetric`.
  - Every icon-only control has a label.
  - Repeating animations stop under Reduce Motion.
  - Previews at an accessibility size still lay out.

### Q-11 · The check-in card shows another day's "yesterday"
- **Status:** done (PR #45)
- **Size:** S   ·   **Merge:** auto
- **Problem:** The cached snapshot stores yesterday's HRV and average heart rate as plain numbers. When Today renders a cache synced on an earlier day (cold launch, or a sync that kept the cache), the morning check-in card shows those values as yesterday's, though they belong to the day before the sync.
- **Where:** `HealthDataSnapshot.yesterdayHRV` / `yesterdayAvgHeartRate` (`PaceOffShared/HealthDataCache.swift`); `TodayViewModel.applySnapshot`; the check-in card.
- **Done when:**
  - Day-relative values from a snapshot synced on an earlier calendar day aren't shown as yesterday's. Either hide them, or label them with their day.
  - A pure check with tests decides it.

### Q-12 · Session notes describe the peak session in every week
- **Status:** done (PR #47)
- **Size:** S   ·   **Merge:** auto
- **Problem:** A quality session's distance follows the week's volume (70% in week 1, 30% in race week), but its notes always describe the peak session: week 1's 9.8 km marathon threshold says "WU 3 km · 5 × 1.6 km @ T w/ 250 m jog · CD 2 km", which is 14 km. Found in R-05b.
- **Where:** `TrainingPlanGenerator` (`thresholdNotes`, `intervalNotes`, `materialise`).
- **Done when:**
  - Each week's session is the peak session cut to its distance: fewer reps, never a larger share of the session than at the peak, with the warm-up and cool-down taking the rest. Its notes add up to its distance (to the tenth of a km they show) in every week, 5K and 10K included.
  - A session's distance comes from its parts, so the two can't drift apart; 5K and 10K sessions keep their distances.
  - Tests over every goal × tier × week, full-length, low-start and race-date plans.

---

## Visual check queue

The loop works in a cloud session with no simulator: CI proves a change compiles and the tests pass, not how it looks. Every merged PR that changes UI is added here. The owner ticks it after a look on a device, in Light and Dark Mode.

- [ ] The lark icon: on the Home Screen in light, dark and tinted, on the watch's round app grid (wing and beak inside the circle), in Settings and pushes at small sizes, and as the mark on the welcome screen
- [ ] The Runlark colours (needs a real iPhone and Apple Watch): the launch screen, the lark on navy, handing over to the splash without a jump; the photo behind the sign-in screen on a small and a large iPhone and on iPad, at large text sizes too; orange buttons and links beside the indigo fitness and plan data in Light and Dark Mode; the watch app's orange accent
- [ ] The new name, Runlark: under the icon on iPhone and Apple Watch, on the splash, welcome and sign-in screens (one line at large text sizes), in the widget gallery and the watch's complication list, as the title of a push, in the Health and location prompts, and in "Hey Siri, what's my run today in Runlark"
- [ ] Pace Score: the plan picker's intro, the plan detail's pace line, Plan settings' "Pace Score" row, and the "Training plan retuned" notification
- [ ] PR #92 (needs a real iPhone): the birthday step skipped after allowing Health, and shown without it; the name field above the keyboard; Profile's settings as a native list (Notifications and Health open in place; only the link opens Apple Weather); ending a plan changes Today at once; the "Plan done" card after a plan's last day; run detail in miles (feet, °F by region); VoiceOver over the pace chart and Profile
- [ ] PR #91 (needs an iPhone with Apple Intelligence, 15 Pro or later): after a run, the notification, Today's run card with the note, and the run's own screen: read ten notes marked "Written by Apple Intelligence" and check that none says something the numbers don't; "Use the original wording"; Profile's "Notes by Apple Intelligence" switch. On any iPhone: Today's hero opens "Why this today"; the morning push on a yellow or red day leads with the reason; History's verdict under each run since the ledger began
- [ ] PR #87: the plan picker's "New or coming back" cards (first after a month away or with no runs, else last), the run days menu, the plan preview, the Plan tab during the plan (sessions done, Repeat a week, All weeks) and after it ("30 minutes, no walk breaks"), Today on a session day; on a real Apple Watch: the tap when a run turns into a walk with the wrist down, in our app, and "Run" / "Walk" step names in Apple's Workout app
- [ ] PR #90: on a warm day with weather advice on and a plan run: "Paces eased …" on Today's "When to run" card, the same band in the push, the widget, our watch app and Apple's Workout app
- [ ] PR #88: the VO₂ max screen's "The next 8 weeks" card with real readings: the two bands, the Today line, the month labels, and the sentence; at the largest text sizes and in Increase Contrast
- [ ] PR #89 (needs a real iPhone with WeatherKit on for the App ID): Profile → Weather-aware advice: iOS's location prompt, then Today's "When to run" card within seconds; the next morning's push leading with the window; the "Location is off" line after refusing; off removes the card
- [ ] PR #86: the afternoon push's "Just 10 minutes" button (touch and hold the push): it opens Today with the day already changed; after choosing, the Lock Screen widget, Siri, our watch app and Apple's Workout app all say 10 minutes, and Undo brings the day back
- [ ] VO₂ max and breaks (PR #85): at the largest text sizes, Today's paired cards stacked one under the other; the VO₂ max screen (range bar, "going the wrong way" card, steps, the chart's average band), Today after a week or more without a run (warning card, Running above Recovery), the VO₂ max cards' "Below average" line, the one-time Health sheet asking for sex, and the away nudges on the Lock Screen
- [ ] PR #83: on an iPad with real Health data: Statistics (range picker, totals, bars, this year against last, trends; touch and hold a chart for one reading), Runs beside the open run and its sort menu, the avatar's Profile, onboarding (four steps, iPad copy), landscape, a narrow window, the sidebar, ⌘1 / ⌘2 / ⌘R, VoiceOver over the charts, Increase Contrast and Reduce Transparency. On iPhone: run detail's tiles now fit as many columns as the width allows
- [ ] PR #82 (needs a real iPhone and Apple Watch): today's run reaches the watch after the iPhone app refreshes, and leaves it after Delete My Data; a short run with a pause: GPS route on the iPhone's run detail, pace, heart rate, the tap when a step changes, the summary; the dimmed (Always On) run screen; each complication on a face, a tinted one too, and the Smart Stack widget
- [ ] PR #81: "Continue without an account" on the sign-in screen, and Profile without Sign Out after it; a cold launch opening straight on Today with no splash; Today's hero and the Plan hero in the deeper blue, with the solid tone pill and the white Open Health button; the darker orange, green, amber and teal text in light, dark and Increase Contrast; the widget's status symbols on the Lock Screen and in a tinted Home Screen; "Reworded by Apple Intelligence" under the voice line; Edit Profile's "Discard your changes?" on Cancel, and no swipe-to-dismiss with changes; onboarding's glass Back button
- [ ] PR #79: nothing should look different in English: onboarding (every step's title, subtitle and buttons), Profile (PB label, prediction basis line, preference rows), Edit Profile's time wheels, the Plan tab (subtitle, hero, week rows, plan rows), plan detail and the picker's chips, plan settings, sign-in's error line, and the legal screens
- [ ] PR #78: nothing should look different in English: Today (race countdown, plan line, streak, "Last run", today's run badge), run detail (summary tiles, zones, splits header, dynamics decimals), the week, readiness and the HRV / resting HR / VO₂ max screens' baseline and trend lines; History's month headers
- [ ] PR #76: in Miles, a threshold or interval day's notes on the Plan tab and in plan detail ("WU 1.9 mi · 5 × 1600 m @ T …"), run detail's "PACE PER MILE" chart, table and headline ("s/mi"), and "Mile" under Best efforts
- [ ] PR #75: Profile → Units (Kilometres/Miles menu) and, after switching to Miles: Today (hero, Last 7 days, Last run, Today's run), History rows, Trends (weekly distance, pace and their charts), run detail (distance, pace, speed, elevation axis), the week screen, the Plan tab and plan detail, Profile's goal and prediction line
- [ ] PR #74: with the phone's region set to the US: Today's hero in miles ("6 mi"), the plan line, the voice line, a push, the widget and Siri all in miles; with a European region, unchanged
- [ ] PR #72: "Hey Siri, what's my run today in Runlark" and "How ready am I in Runlark" (the Shortcuts app lists both), and the "Today's Run" control in Control Center opening Today
- [ ] PR #71: run detail's "Heart rate zones" card (one bar, five rows with bpm ranges and minutes, the orange tortoise note on an easy run run too hard), and the week screen's "Easy and hard" card ("78% easy · 22% hard", its bar and notes)
- [ ] PR #69: after answering Unwell on Today: the hero reads Rest, the voice line "You said you're unwell. Rest today: …", the plan line "…, rest today: you're unwell", the widget shows Rest, and today's workout leaves the watch's Workout app
- [ ] PR #68: Today's "How do you feel?" card above Readiness (five buttons in a grid, at large text sizes too), the folded "You feel tired today · Change" row, Clear, and the readiness screen's "How you feel" card; after an answer the readiness card and hero update
- [ ] PR #65: the readiness screen's Sleep card (teal bed, "6:42 asleep", "18% below your 14-night average of 8:10", its grade dot) under HRV and Resting HR, and the three-signal rules card
- [ ] PR #64: on the first open after updating, Health's permission sheet asks for Sleep once (an existing runner, not through onboarding); afterwards the readiness card's sentence on a short night ("Less sleep than usual last night — keep it easy.")
- [ ] PR #63: Profile's prediction line "Projected from your 10 km best on 3 Nov (45:00)."
- [ ] PR #62: the plan detail's pace line ("Paces from your 10 km on 3 Nov (48:12). Pace Score 47.") under the chips, at large text sizes too
- [ ] PR #61: Profile's "Best efforts" card (under goal and prediction), run detail's "Best efforts" section under the splits with the orange "Best" mark, and the "New best: …" notification after a fast run
- [ ] PR #59 (needs a real iPhone and Apple Watch): the Plan tab's "Send workouts to Apple Watch" row and its permission prompt; the next seven days' runs in the watch's Workout app under Runlark; start a threshold session and check the warm-up, the reps with their pace alerts, the jogs and the cool-down; how many workouts the watch accepts; whether Workout Buddy speaks during one; switching off removes them
- [ ] PR #57: on a fresh install, the Health permission sheet lists only read access (no "Runlark would like to update" section); the background refresh and the workout observer still wake the app (Q-07's check)
- [ ] PR #56: Today's hero on a capped day: the footnote "Kept to 11 km: 10% past your longest run of the last 30 days." and the plan line's "(plan: 18.0 km)"
- [ ] PR #55: on a plan run day Today's hero shows the plan's distance with decimals ("10.8 km"), on a plan rest day "Rest" with no "km"; the plan line's ", run easy today" / ", cut to an easy run" on a yellow or red day; the run card's "Target hit" against the plan run; the widget (all families) showing the same distance, and "Rest" on a rest day
- [ ] PR #51: on a strength-only day, the widget dot stays orange/red until a strength workout is in Health, then green with "Strength: … ✓"; after a run on a strength day, the 17:30 push "Run done. Strength left today: …"
- [ ] PR #50: the plan picker's Cross training control and the "N strength/wk" chip; the plan detail's strength rows (preview "Plan detail — Medium half with kettlebell"); the Plan tab hero on a strength day and the week rows; Plan Settings' Cross training row; Today's plan line on a strength day; the widget's "Strength: Kettlebell · 35 min" (systemSmall preview)
- [ ] PR #47: plan detail session notes in week 1, mid-build and race week match each session's distance (fewer reps, warm-up and cool-down to 0.1 km; one rep, no jog, in race week)
- [ ] PR #46: the plan detail's orange "too few weeks" line (preview "Plan detail — beginner's marathon, 8 weeks"); half and marathon plans' longer threshold and interval sessions with their notes, and the shorter Saturday easy run before a Sunday long run
- [ ] PR #45: Today's HRV and Resting HR cards: "Yesterday" / "Avg yesterday 58 bpm" after a sync today; after a cold launch on a cache from an earlier day, the weekday ("Thursday", "Avg Thursday 58 bpm"); a week-old cache shows no yesterday values
- [ ] PR #44: at the largest accessibility text size: Today's hero, Plan, Week, VO₂ max, Heart trend and Run detail heroes, Profile's goal card, onboarding; onboarding with Reduce Motion; VoiceOver on the profile-photo picker
- [ ] PR #43: Profile's hero without the chips and the goal card (PB row, race countdown with and without a prediction); Trends with no data
- [ ] PR #42: Profile's Delete My Data button and confirmation, the reworded Sign Out confirmation; on a device, onboarding starts fresh afterwards and the widget shows "Open Runlark"
- [ ] PR #41: on a device, a run finished on Apple Watch with the phone locked stops the afternoon reminder and shows on the widget without opening the app
- [ ] PR #40: Profile → Notifications: the Daily pushes switch, the afternoon at :30, steppers greyed out when off; on a device, the permission prompt when switching on after "Not now"
- [ ] PR #39: the VO₂ max screen's trend line (falling / flat / rising / not enough readings) and its What it means copy
- [ ] PR #38: the onboarding PB step (new title, distance picker), Profile → Edit PB section, Profile's "10K PB" chip and "PB · 10K" row
- [ ] PR #37: Today with no runs (preview "Today (first run)"): the Log your first run card, its glass Open Health button on the blue card, and that it opens Health
- [ ] PR #35: Plan tab with a race further out than the plan (preview "Plan tab — starts later"): "Starts 3 Mar" subtitle and hero, the First week card with no day marked, the Starts row; the plan detail's start line and Settings → Starts
- [ ] PR #32: Today's Readiness card (chevron) and its screen: the verdict, the two signal cards with their grades (each opening its HRV / Resting HR screen), the rules card, and the not-enough-history state
- [ ] PR #31: Today's Last 7 days card (chevron) and the week screen, with and without a plan: the bars and dashed plan lines, the plan card and its "Open training plan" button switching tabs, the day cards and their marks, a run opening its detail
- [ ] PR #30: Today's Last run card (chevron) and the run detail: start–end time, the summary tiles, the heart rate chart, the elevation profile, the splits table; a treadmill run shows "Indoor" and no elevation
- [ ] PR #29: Today's HRV and Resting HR cards (chevron) and their detail screens: the summary line's colour, the Week / Month / 3 Months picker, the dashed baseline, the "baseline appears after N more days" line with short history, and the empty state
- [ ] PR #28: onboarding's notifications step: "Not now" goes straight to the last step with no system prompt (and hides while the prompt is up); "Allow Notifications" still shows it; the new footnote; Profile → Notifications → "Allow notifications" shows the prompt after a "Not now"
- [ ] PR #27: the widget (all four families) right after a run logged in the app, and after midnight before opening the app: "—", "Open Runlark" and a grey dot; the stale entry in the systemSmall preview
- [ ] PR #25: the Plan tab on race day (hero "Race day", the race row marked in the week), the plan detail week with the race, and Today's plan line "… plan · Race day"; a new race plan's week 1 can show a few days already past
- [ ] PR #20: Today's "N-day streak" label now shows before today's run, and the hero card's voice line follows the new states (streak, recovery, ran today)
- [ ] PR #17: splash → sign-in hand-off, Health-style Today (with and without data), Plan tab (with and without a plan), Profile sheet from the avatar, Trends

## Done

Newest first. The loop adds one line per merged item.

- 2027-01-01 · New app icon, the lark, on iPhone, Apple Watch and in the app
- 2027-01-01 · The app is called Runlark, because another running app is called Pace Off; bundle IDs, the App Group and saved data are unchanged
- 2027-01-01 · The fitness number behind the paces is called Pace Score in the app and the App Store texts; saved plans are unchanged
- 2026-12-31 · RC: legal texts without the placeholder note, public privacy and support pages, no unused background audio on the watch, and planned rest no longer called a skip
- 2026-12-28 · RC: a privacy manifest in each app and extension bundle, which App Store Connect asks for since May 2024, checked in the built app by CI
- 2026-12-26 · F-19: the coach's note after every run (seven verdicts, on Today, run detail and History, and one notification), why today's run is what it is, and Apple Intelligence's wording within `NarrationCheck` (PR #91)
- 2026-12-26 · F-22: heat in the run's window slows the pace band everywhere it's shown, and a window after dark suggests a Check In (PR #90)
- 2026-12-26 · F-38: the VO₂ max screen shows two eight-week futures as bands, three runs a week against no change, from published rates (PR #88)
- 2026-12-26 · F-10b: the morning push says when to run, by Apple Weather's forecast, behind a Profile switch; Today shows the same (PR #89)
- 2026-12-26 · D-01: the Apple Watch app rewritten: the day reaches the watch, Today, run and summary screens, route recording, complications (PR #82)
- 2026-11-17 · F-08a3: the day's words from `PaceOffShared` reach the String Catalog: voice lines, readiness sentences, adjustment and cap notes, check-in answers, tone names and the run-window reason (PR #80)
- 2026-11-16 · F-08a2b: onboarding, Profile, the plan screens, sign-in and the legal screens reach the String Catalog; the English legal text is unchanged (PR #79)
- 2026-11-15 · F-08a2: the daily screens' text reaches the String Catalog (Today, History, Trends, run detail, the week, readiness, HRV, resting HR, VO₂ max), in whole sentences, with locale decimals (PR #78)
- 2026-11-14 · F-08a1: String Catalogs in the app and the widget, the compiler extracting their strings, CI exporting the list, and the rule for new copy in CLAUDE.md; F-08 split into F-08a1–a4 and F-08b (PR #77)
- 2026-11-13 · F-01d: quality-session notes in the runner's unit (in miles, reps under 2 km in metres), run detail's splits per mile with the pace-decay note in s/mi, and the mile as a best effort; F-01 is done (PR #76)
- 2026-11-13 · F-01c: History, Trends, run detail, the week, the plan screens and Profile show the runner's unit, and Profile has a Kilometres/Miles choice that reworks Today at once (PR #75)
- 2026-11-13 · F-01b: the day is said in the runner's unit (miles from a US or UK locale): the daily target in whole units under its cap, plan workouts, voice lines, pushes, the widget, Siri and Today's hero (PR #74)
- 2026-11-12 · F-01a: `DistanceUnit` (kilometres or miles, the locale's by default, kept in App Group defaults) and `UnitFormatter` for distances, paces, speeds and whole units under a cap, locale decimals; nothing uses it until F-01b (PR #73)
- 2026-11-12 · F-16: Siri and Shortcuts answer "What's my run today?" and "How ready am I?" from the cached day, and a Control Center control opens Today (PR #72)
- 2026-11-12 · F-15b: run detail shows time in heart-rate zones with the easy-run note, and the week screen the week's easy/hard balance with the notes (PR #71)
- 2026-11-12 · F-15a: heart-rate zones from the 90-day max HR (else age), time in zones, and the easy-run check against the day's ledger row; not shown until F-15b (PR #70)
- 2026-11-12 · F-20c: on Unwell the day is rest everywhere: Today's hero and voice line, one morning push and no reminders, the widget, and no run sent to the watch; the race is left alone (PR #69)
- 2026-11-12 · F-20b: Today asks "How do you feel?" (one tap, changeable), the answer reworks the day, and the readiness screen shows it as a signal card (PR #68)
- 2026-11-12 · F-20a: the runner's morning answer (Fresh, Normal, Tired, Sore, Unwell) is a readiness signal and goes into the run ledger; nothing asks yet (PR #67)
- 2026-11-12 · F-18: `RunLedger` keeps each day's prescription as shown and the day each run belongs to in `run-ledger.json`; a run's `id` is its Health workout UUID (PR #66)
- 2026-11-12 · F-13b: the readiness screen shows last night's sleep as its third signal card, and its rules name the three signals (PR #65)
- 2026-11-12 · F-13a: readiness reads last night's time asleep against the 14-night average (15% short yellow, 30% red), with HRV and resting HR; Health's sleep is read, and asked for once (PR #64)
- 2026-11-12 · F-17b: the race prediction also projects from the last 90 days' 5 km, 10 km and half best efforts, and Profile names the one it used (PR #63)
- 2026-11-12 · F-17a: a plan's paces come from the higher of the last 90 days' 5 km, 10 km and half best efforts and Health's VO₂ max (`PaceSource`), in the picker, the rebuild and the retune; the plan detail says where they come from (PR #62)
- 2026-11-12 · F-14b: the app reads the routes of runs not yet looked at, keeps the fastest 1 km, 5 km, 10 km and half, makes a faster one the PB for its distance, sends one notification for a new best, and shows the bests in Profile and run detail (PR #61)
- 2026-11-12 · F-14a: `BestEfforts` finds a run's fastest 1 km, 5 km, 10 km and half marathon from its route and keeps the faster across runs; not wired up until F-14b (PR #60)
- 2026-11-12 · F-12b: the Plan tab's "Send workouts to Apple Watch" switch schedules the next seven days' runs into Apple's Workout app through WorkoutKit, with pace alerts; today's follows the day's prescription; removed when the switch, the plan or the runner's data goes (PR #59)
- 2026-11-12 · F-12a: `WorkoutBlocks` turns a plan workout into the steps a watch runs (warm-up, repeated work and recovery, cool-down, with pace bands); quality sessions follow their notes and add up to their distance; not sent anywhere until F-12b (PR #58)
- 2026-11-12 · Q-13: the iPhone app asks Health for read access only and no longer declares a Health write string, a motion string or the remote-notification and processing background modes it never used; Step 0 is done (PR #57)
- 2026-11-12 · R-11: no prescribed run is longer than 110% of the longest run of the previous 30 days: the daily target and today's plan run are kept to it, and Today and the push say so; the race is never cut (PR #56)
- 2026-11-12 · R-10b: Today's hero, its badge, the voice line, the pushes and the widget show the day's one prescription: the plan's run as readiness changed it, "Rest" on a plan rest day, the daily target without a plan workout; a push never names two distances (PR #55)
- 2026-11-12 · R-10a: `DayPrescription` gives the one prescription for today (the plan's workout as readiness changes it, rest on a plan rest day, the daily target without one); nothing shows it until R-10b (PR #54)
- 2026-11-12 · R-12: an Apple Intelligence rewording is shown only when it carries exactly the canned line's numbers (`NarrationCheck`); accepted rewordings are reused, and the background refresh no longer calls the model (PR #53)
- 2026-11-12 · Roadmap re-ordered after the competitor research: Steps 0 to 3 replace the waves, with the no-backend architecture plan (`ARCHITECTURE.md`) and the research report (`docs/research-2026-11.md`); no code changed (PR #52)
- 2026-11-11 · F-11c: a strength workout in Health ticks off the plan's session: it leaves the pushes, a run day with the session still to do gets one afternoon reminder, and the widget dot waits for it on a strength-only day (PR #51)
- 2026-11-10 · F-11b: strength sessions show in the plan picker (Cross training), plan detail, Plan tab, Plan Settings, Today's plan line, the pushes and the widget (PR #50)
- 2026-11-10 · F-11a: plans can carry kettlebell or free-weight sessions (1 a week Easy, 2 Medium and Aggressive), placed on free days by the rules, easing off in the taper; in the model only until F-11b shows them (PR #49)
- 2026-11-09 · F-10a: RunWindowPlanner picks when to run from an hourly forecast (rain, heat or cold, wind, darkness, in that order) with the morning push's reason line; not wired up until F-10b (PR #48)
- 2026-11-08 · Q-12: a quality session below the peak is the peak session cut to its distance, so its notes add up in every week (PR #47)
- 2026-11-08 · R-05b: half and marathon quality sessions are longer, the easy run before the long run keeps to 60% of it and the other to 80%, and a plan that can't build far says so (PR #46)
- 2026-11-08 · Q-11: yesterday's HRV and average heart rate name their own day when the cached snapshot was synced on an earlier day, and hide from a week back (PR #45)
- 2026-11-08 · Q-10: the big custom font sizes follow Dynamic Type (scaledFont), the photo picker has a VoiceOver label, and repeating or sliding animations respect Reduce Motion (PR #44)
- 2026-11-08 · Q-09: Profile shows the goal, PB and race day once and refreshes its prediction after a Health sync; Trends cards have empty states (PR #43)
- 2026-11-08 · Q-08: Profile has Delete My Data; it and sign-out erase every App Group key and file, cancel every push and reset the widget (PR #42)
- 2026-11-08 · Q-07: Health observers on workouts and VO₂ max wake the app for a new run; an expiring background task completes from its handler (PR #41)
- 2026-11-08 · Q-06: notification settings show the times pushes fire at, get an on/off switch, and reschedule at once (PR #40)
- 2026-11-08 · Q-05: the VO₂ max trend needs 3 readings over 14 days and a change beyond noise before it moves the target; the VO₂ max screen reads the same rule (PR #39)
- 2026-11-08 · Q-04: the PB records its distance; a PB for another distance converts through VDOT for the plan and the prediction (PR #38)
- 2026-11-08 · Q-03: no target and no pushes until Health holds a run; Today shows how to log a first run instead (PR #37)
- 2026-11-08 · Q-02: Sign in with Apple asks only for the name, never the email (PR #36)
- 2026-11-08 · R-07b: a race further out than the plan starts the plan later, so it ends on race day; the Plan tab says when it starts (PR #35)
- 2026-11-08 · R-05: the long run takes at most 45 / 35 / 30% of a week with three / four / five runs, the cut going to the easy runs; week 1 starts from the runner's longest recent run (PR #34)
- 2026-11-08 · T-01: every push to main builds Release for a device and, once the App Store Connect key's secrets exist, uploads to TestFlight; every item is now auto-merged (PR #33)
- 2026-11-08 · F-09d: Readiness opens a screen with each signal against its baseline, how the two combine and what each colour does to the target; every Today card now has a detail (PR #32)
- 2026-11-08 · F-09c: Last 7 days opens a week screen: each day's runs and, with a plan, its workout marked done, to do, missed or rest, with a way to the Plan tab (PR #31)
- 2026-11-08 · F-09b: Last run opens the run's detail, which now shows every figure Health recorded, heart rate over time, the elevation profile and a splits table (PR #30)
- 2026-11-08 · F-09a: the HRV and Resting HR cards open detail screens with their baseline, a Week / Month / 3 Months chart and how readiness grades them (PR #29)
- 2026-11-08 · Q-01: "Not now" on onboarding's notifications step moves on without asking iOS for permission (PR #28)
- 2026-11-07 · R-09: the app reloads the widget after each refresh; its timeline turns at noon and midnight, and a day cached earlier shows "Open Runlark", never as today's (PR #27)
- 2026-11-06 · R-08: a slow runner's measured VO₂ max or PB is used (below VDOT 20 it's raised to 20); junk readings (outside 10–90) are ignored; the beginner default only when there's no usable measurement (PR #26)
- 2026-11-05 · R-07a: a reachable race is the plan's last day, counted back from it, with a rest day and no hard sessions before it; R-07b blocked (PR #25)
- 2026-11-04 · R-06: weekly distance rises at most 10% a week; plans shortened by a race date peak lower instead of jumping (PR #24)
- 2026-11-03 · R-04: restart days capped by the 1.4× ceiling; the shown whole km never exceeds the day's cap (PR #22)
- 2026-11-02 · R-03: a locked, failed or empty Health read keeps the cache; only a fresh read retunes the plan (PR #21)
- 2026-10-31 · R-02: a run yesterday is never a skip; rest copy on recovery days; streak day number fixed via RunStreak (PR #20)
- 2026-10-30 · R-01: daily pushes are one-shot for today only; last call only after a skipped day; sign-out clears them (PR #19)
- 2026-10-26 · Redesign: icon colours in the app, Health-style Today, Plan tab, Profile behind the avatar, Dark Mode card fix (PR #17)
- 2026-10-26 · New running-track app icon (PR #16)
- 2026-10 · CI on GitHub Actions, plan-aware widget, readiness feeding the daily target, test-suite fixes (PRs #14, #15)
- 2026-10 · Background plan sync (PR #13), readiness traffic light, pace-decay analysis, Liquid Glass Today
