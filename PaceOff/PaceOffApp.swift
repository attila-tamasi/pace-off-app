// PaceOffApp.swift
// iOS app entry point. Owns the launch-flow state machine:
//   .splash → .auth → .onboarding → .main
// A runner who is already set up starts at .main: the splash is for the
// first launch only.

import SwiftUI

@main
struct PaceOffApp: App {

    // @Observable types — owned by the App via @State so SwiftUI keeps them
    // alive for the scene's lifetime. Injected into the environment by type
    // and read in child views with @Environment(MyType.self).
    @State private var health = HealthKitService.shared
    @State private var notifications = NotificationScheduler.shared
    @State private var todayVM = TodayViewModel()
    @State private var profileStore = ProfileStore.shared
    @State private var appleSignIn = AppleSignInService.shared
    @State private var planStore = TrainingPlanStore.shared

    @AppStorage(AppGroup.Keys.authComplete, store: AppGroup.sharedDefaults)
    private var authComplete: Bool = false
    @AppStorage(AppGroup.Keys.onboardingComplete, store: AppGroup.sharedDefaults)
    private var onboardingComplete: Bool = false

    @State private var stage: Stage = .splash

    /// The app has been in the background since the last refresh. A cold
    /// launch that opens on .main refreshes from its own task instead.
    @State private var returnsFromBackground = false

    @Environment(\.scenePhase) private var scenePhase

    enum Stage {
        case splash
        case auth
        case onboarding
        case main
    }

    init() {
        // BGTaskScheduler refuses registrations after launch finishes, so we
        // register the handler here, before any scene attaches.
        BackgroundRefreshService.shared.register()
        WatchDaySender.shared.activate()
        NotificationActions.shared.register()
        // Health observers must be running by the end of launch for iOS to
        // wake the app with a new workout. Before onboarding has asked for
        // Health access they'd only fail, so they start once it's done.
        let defaults = AppGroup.sharedDefaults
        if defaults?.bool(forKey: AppGroup.Keys.onboardingComplete) == true {
            if !AppDevice.isStatisticsOnly { BackgroundRefreshService.shared.startHealthObservers() }
            if defaults?.bool(forKey: AppGroup.Keys.authComplete) == true, ProfileStore.shared.isSetUp {
                _stage = State(initialValue: .main)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            Group { if let shot = UserDefaults.standard.string(forKey: "shot") { ShotScreen(name: shot) } else { content } }
                .environment(health)
                .environment(notifications)
                .environment(todayVM)
                .environment(profileStore)
                .environment(appleSignIn)
                .environment(planStore)
                .preferredColorScheme(.none)
                .tint(.accentColor)
                .animation(.easeInOut(duration: 0.35), value: stage)
                .onReceive(NotificationCenter.default.publisher(for: .paceOffSignOut)) { _ in
                    handleSignOut()
                }
        }
        .commands { PadCommands() }
        .onChange(of: scenePhase) { oldPhase, newPhase in
            if oldPhase == .background || newPhase == .background { returnsFromBackground = true }
            switch newPhase {
            case .active:
                // Returning to foreground — refresh the health cache so the
                // UI catches up with any data Apple Watch synced while we
                // were backgrounded.
                // The iPad's own screens refresh themselves.
                if stage == .main, returnsFromBackground, !AppDevice.isStatisticsOnly {
                    returnsFromBackground = false
                    Task { await todayVM.refresh() }
                }
            case .background:
                // Queue another BG refresh so iOS has a fresh request to
                // dispatch ~6 hours from now.
                if !AppDevice.isStatisticsOnly { BackgroundRefreshService.shared.scheduleNext() }
            default:
                break
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch stage {
        case .splash:
            SplashView(onFinished: advanceFromSplash)
                .transition(.opacity)

        case .auth:
            AuthGateView(onContinue: completeAuth)
                .transition(.opacity)

        case .onboarding:
            OnboardingFlow(onComplete: completeOnboarding)
                .transition(.opacity)

        case .main:
            if AppDevice.isStatisticsOnly {
                PadRootView()
                    .task { await appleSignIn.refreshCredentialState() }
                    .transition(.opacity)
            } else {
                coachRoot
            }
        }
    }

    /// The iPhone app: the day's target, the plan and the pushes.
    private var coachRoot: some View {
        RootView()
            .task {
                // Show cached data immediately, then refresh in the
                // background. First launch falls straight through to
                // refresh() since hydrate is a no-op without a file.
                await todayVM.hydrateFromCache()
                await todayVM.refresh()
                await appleSignIn.refreshCredentialState()
            }
            .onReceive(NotificationCenter.default.publisher(for: .paceOffMinimumChosen)) { _ in
                Task { await todayVM.setMinimumDay(true) }
            }
            .transition(.opacity)
    }

    // MARK: - Transitions

    private func advanceFromSplash() {
        if !authComplete {
            stage = .auth
        } else if !onboardingComplete || !profileStore.isSetUp {
            // Defensive: a legacy install may have flipped
            // `onboardingComplete` before we had a profile-setup step. In
            // that case send them back through onboarding so we land with
            // a valid profile.
            stage = .onboarding
        } else {
            stage = .main
        }
    }

    private func completeAuth() {
        authComplete = true
        stage = .onboarding
    }

    private func completeOnboarding() {
        onboardingComplete = true
        stage = .main
        if !AppDevice.isStatisticsOnly { BackgroundRefreshService.shared.startHealthObservers() }
    }

    private func handleSignOut() {
        // ProfileStore already erased everything on disk, the flow flags
        // included. Drop what's held in memory too, then start over.
        todayVM = TodayViewModel()
        appleSignIn.reset()
        stage = .auth
    }
}

extension Notification.Name {
    /// Posted by ProfileStore.signOut() so the app shell can reset its flow.
    static let paceOffSignOut = Notification.Name("PaceOffSignOut")
    /// Posted when the runner switches between kilometres and miles, so
    /// Today works the day out again in the new unit.
    static let paceOffUnitsChanged = Notification.Name("PaceOffUnitsChanged")
    /// Posted when the runner chose the ten-minute minimum on a push.
    static let paceOffMinimumChosen = Notification.Name("PaceOffMinimumChosen")
}

// TEMPORARY: screenshots on the PR.
struct ShotScreen: View {
    let name: String
    @State private var vm: TodayViewModel
    @State private var store: TrainingPlanStore
    init(name: String) {
        self.name = name
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        func run(_ ago: Int, _ min: Double) -> RunRecord {
            let d = cal.date(byAdding: .day, value: -ago, to: today)!.addingTimeInterval(3600)
            return RunRecord(startDate: d, endDate: d.addingTimeInterval(min * 60), distanceMeters: min * 120, durationSeconds: min * 60)
        }
        let store = TrainingPlanStore.shared
        let start = cal.date(byAdding: .day, value: -4, to: today)!
        var plan = RunWalkPlanner.plan(.backToRunning, anchor: Weekday(date: Date()), longestRunSeconds: 1_800, today: start)
        let session = RunWalkPlanner.weeks[3]
        var vm = TodayViewModel.preview(voiceLine: VoiceCopy().todayCard(for: .runWalk(session.structure)), planStatus: PlanDayStatus(workout: Workout(session), isCompleted: false))
        vm.shotRuns([run(4, 30), run(2, 30)])
        switch name {
        case "done":
            plan = RunWalkPlanner.plan(.startRunning, anchor: .sunday, today: cal.date(byAdding: .day, value: -80, to: today)!)
            let runs = (0..<27).map { run(79 - $0 * 2, 45) }
            plan = plan.advancingRunWalk(runs: runs, lastRunBeforeToday: nil) ?? plan
            vm.shotRuns(runs)
            store.setActive(plan)
        case "away": store.clear(); vm = TodayViewModel.preview(voiceLine: "43 days of rest is plenty. 3 km easy gets you back.", todayRun: nil, daysOff: 43)
        case "picker": store.clear()
        default: store.setActive(plan)
        }
        _store = State(initialValue: store); _vm = State(initialValue: vm)
    }
    var body: some View {
        NavigationStack {
            switch name {
            case "today", "todaydark", "todaybig", "away": TodayView()
            case "detail": TrainingPlanDetailView(plan: RunWalkPlanner.plan(.backToRunning, anchor: .sunday, longestRunSeconds: 1_800))
            default: PlanTabView()
            }
        }
        .preferredColorScheme(name.hasSuffix("dark") ? .dark : .light)
        .dynamicTypeSize(name.hasSuffix("big") ? .accessibility2 : .large)
        .environment(vm).environment(store).environment(PreviewProfileStore.populated)
        .environment(HealthKitService.shared).environment(AppNavigation())
    }
}
