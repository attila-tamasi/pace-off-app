// PaceOffApp.swift
// iOS app entry point. Owns the launch-flow state machine:
//   .splash → .auth → .onboarding → .profileSetup → .main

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
        // Health observers must be running by the end of launch for iOS to
        // wake the app with a new workout. Before onboarding has asked for
        // Health access they'd only fail, so they start once it's done.
        if AppGroup.sharedDefaults?.bool(forKey: AppGroup.Keys.onboardingComplete) == true,
           !AppDevice.isStatisticsOnly {
            BackgroundRefreshService.shared.startHealthObservers()
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if ProcessInfo.processInfo.arguments.contains("-shots") { ShotHost() } else { content }
            }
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
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                // Returning to foreground — refresh the health cache so the
                // UI catches up with any data Apple Watch synced while we
                // were backgrounded.
                // The iPad's own screens refresh themselves.
                if stage == .main, !AppDevice.isStatisticsOnly {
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
            AuthGateView(onAuthenticated: completeAuth)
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
}

// TEMPORARY: screenshots on CI, removed before review.
struct ShotHost: View {
    private var args: [String] { ProcessInfo.processInfo.arguments }
    private func value(_ key: String) -> String? {
        args.firstIndex(of: key).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
    }
    var body: some View {
        let width = value("-width").flatMap(Double.init)
        PadRootView(store: value("-empty") == nil ? .preview : StatisticsStore(runs: [], vo2Max: [], restingHeartRate: [], hrv: []))
            .environment(\.horizontalSizeClass, (width ?? 1366) > 700 && UIDevice.current.userInterfaceIdiom == .pad ? .regular : .compact)
            .frame(width: width.map { CGFloat($0) }, height: width == 1366 ? 1024 : nil)
            .scaleEffect(width == 1366 ? 1024 / 1366 : 1)
            .defaultScrollAnchor(value("-bottom") == nil ? nil : .bottom)
            .task {
                guard value("-landscape") != nil,
                      let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
            }
    }
}
