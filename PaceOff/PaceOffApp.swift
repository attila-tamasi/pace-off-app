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
            content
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
        if let shot = UserDefaults.standard.string(forKey: "shot") {
            NavigationStack { TodayView() }
                .environment(TodayViewModel.preview(
                    voiceLine: shot == "offer" ? "Yesterday was 8. Today is 8. Earn the streak."
                        : shot == "done" ? "You didn't feel like it and went anyway. Today counts."
                        : "10 easy minutes. Getting out the door is the whole job.",
                    todayRun: shot == "done" ? RunRecord(startDate: Date(), endDate: Date(), distanceMeters: 1_620, durationSeconds: 640) : nil,
                    readiness: .sampleGreen, minimumChosen: shot != "offer", shortDays: shot == "three" ? 3 : 0))
                .environment(PreviewProfileStore.populated)
                .environment(AppNavigation())
                .dynamicTypeSize(UserDefaults.standard.bool(forKey: "big") ? .accessibility3 : .large)
                .task {
                    guard shot == "three", planStore.activePlan == nil else { return }
                    let plan = TrainingPlanGenerator().generate(TrainingPlanInputs(goal: .halfMarathon, tier: .medium, vo2Max: 48))
                    planStore.setActive(plan)
                }
        } else {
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
