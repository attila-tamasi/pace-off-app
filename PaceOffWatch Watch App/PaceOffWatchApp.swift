// PaceOffWatchApp.swift
// watchOS app entry point: Today, the run in progress, and its summary.

import SwiftUI
import WatchKit

@main
struct PaceOffWatchApp: App {

    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    @State private var receiver = WatchDayReceiver.shared
    @State private var session = WorkoutSessionManager.shared

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let screen = SampleScreen.requested {
                screen
            } else {
                content
            }
            #else
            content
            #endif
        }
        .backgroundTask(.watchConnectivity) {
            await WatchDayReceiver.shared.finishPendingDeliveries()
        }
    }

    private var content: some View {
        WatchRootView()
            .environment(receiver)
            .environment(session)
    }
}

final class WatchAppDelegate: NSObject, WKApplicationDelegate {

    func applicationDidFinishLaunching() {
        WatchDayReceiver.shared.activate()
    }

    /// The app crashed, or was closed by the system, during a run that
    /// HealthKit kept going.
    func handleActiveWorkoutRecovery() {
        Task { await WorkoutSessionManager.shared.recover() }
    }
}

/// One screen at a time, by what the runner is doing.
struct WatchRootView: View {

    @Environment(WatchDayReceiver.self) private var receiver
    @Environment(WorkoutSessionManager.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    /// Read again whenever the app comes to the front, so yesterday's day
    /// doesn't stay up overnight.
    @State private var now = Date()

    var body: some View {
        Group {
            switch session.phase {
            case .idle, .starting:
                NavigationStack {
                    WatchTodayView(day: receiver.day?.asOf(now),
                              lastRun: receiver.lastRun,
                              isStarting: session.phase == .starting,
                              problem: session.problem,
                              onStart: start)
                }
            case .running, .paused:
                RunView(metrics: session.metrics,
                        guide: session.guide,
                        isPaused: session.phase == .paused,
                        elapsed: { session.elapsedSeconds(at: $0) },
                        onPauseResume: session.togglePause,
                        onEnd: session.end,
                        onDiscard: session.discard)
            case .saving:
                Label("Saving your run…", systemImage: "square.and.arrow.down")
                    .font(.headline)
                    .multilineTextAlignment(.center)
            case .finished(let run, let isSaved):
                NavigationStack {
                    SummaryView(run: run, day: receiver.day?.asOf(run.startDate), isSaved: isSaved,
                                onDone: session.dismissSummary)
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { now = Date() }
        }
    }

    private func start() {
        now = Date()
        let day = receiver.day?.asOf(now)
        Task { await session.start(day: day) }
    }
}
