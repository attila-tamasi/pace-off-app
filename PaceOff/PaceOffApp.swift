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
            Group { if ShotHost.mode != nil { ShotHost() } else { content } }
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
            .onReceive(NotificationCenter.default.publisher(for: .paceOffNoteChanged)) { _ in
                Task { await todayVM.reviewTodaysRun() }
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
    /// Posted when the runner took the original wording of a coach's note.
    static let paceOffNoteChanged = Notification.Name("PaceOffNoteChanged")
    /// Posted when the runner chose the ten-minute minimum on a push.
    static let paceOffMinimumChosen = Notification.Name("PaceOffMinimumChosen")
}

// TEMPORARY: screenshots on CI for a design review, never merged.
struct ShotHost: View {
    static var mode: String? { UserDefaults.standard.string(forKey: "shots") }
    static var step: OnboardingStep { OnboardingStep(rawValue: UserDefaults.standard.integer(forKey: "step")) ?? .welcome }
    @State private var ready = false
    private var bottom: Bool { UserDefaults.standard.bool(forKey: "bottom") }
    private static var plan: TrainingPlan {
        TrainingPlanGenerator().generate(TrainingPlanInputs(goal: .halfMarathon, tier: .medium, vo2Max: 49.2, crossTraining: .kettlebell))
    }

    var body: some View {
        Group {
            if ready { screen } else { Color.clear }
        }
        .defaultScrollAnchor(UnitPoint(x: 0.5, y: bottom ? 1 : UserDefaults.standard.double(forKey: "at")))
        .environment(AppNavigation())
        .environment(PreviewProfileStore.populated)
        .task {
            AppGroup.sharedDefaults?.set(true, forKey: AppGroup.Keys.onboardingComplete)
            await HealthDataCache.shared.save(HealthDataSnapshot(runs: RunRecord.samples, vo2Max: VO2MaxSnapshot.samples))
            if ["planactive", "plansettings"].contains(Self.mode) { _ = TrainingPlanStore.shared.setActive(Self.plan) }
            else if Self.mode == "planended" {
                _ = TrainingPlanStore.shared.setActive(TrainingPlanGenerator().generate(TrainingPlanInputs(
                    goal: .tenK, tier: .medium, vo2Max: 49.2, today: Date().addingTimeInterval(-26 * 7 * 86_400))))
            } else { TrainingPlanStore.shared.clear() }
            ready = true
        }
    }

    @ViewBuilder private var screen: some View {
        switch Self.mode {
        case "auth": AuthGateView(onContinue: {})
        case "onb": OnboardingFlow(onComplete: {})
        case "edit": ProfileEditView(profile: .sample, photo: nil)
        case "plansettings": TrainingPlanSettingsView()
        default: NavigationStack { pushed }
        }
    }

    @ViewBuilder private var pushed: some View {
        switch Self.mode {
        case "today": TodayView().environment(TodayViewModel.preview())
        case "ran": TodayView().environment(TodayViewModel.preview(todayRun: .sample, streak: 5, todayNote: .sample))
        case "first": TodayView().environment(TodayViewModel.preview(target: nil, voiceLine: "", yesterday: nil, vo2Max: nil, streak: 0, hrv: nil, avgHR: nil, restingHR: nil, readiness: nil, trends: false, needsFirstRun: true))
        case "history": HistoryView()
        case "trends": TrendsView()
        case "week": WeekDetailView().environment(TodayViewModel.preview())
        case "readiness": ReadinessDetailView().environment(TodayViewModel.preview())
        case "vo2": VO2MaxDetailView()
        case "run": RunDetailView.shot
        case "picker": TrainingPlanPickerView()
        case "plandetail": TrainingPlanDetailView(plan: Self.plan)
        case "planactive", "planended": PlanTabView().environment(TodayViewModel.preview())
        default:
            if bottom {
                GeometryReader { geo in
                    ProfileView().frame(height: 4200).frame(height: geo.size.height, alignment: .bottom).clipped()
                }
            } else { ProfileView() }
        }
    }
}
