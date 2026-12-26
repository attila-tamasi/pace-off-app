// PadRootView.swift
// The app on iPad: statistics and the runs behind them. The daily target,
// the training plan and the pushes stay on iPhone: a plan and the morning
// answer live only on the device they were made on, so an iPad working its
// own day out could contradict the phone.

import SwiftUI

enum AppDevice {
    /// True on iPad, which shows statistics and coaches nothing. What the
    /// app does depends on the device; how a screen is laid out never does,
    /// that follows the window's width.
    @MainActor static var isStatisticsOnly: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }
}

/// Which iPad tab is showing, shared with the menu bar's commands.
@MainActor
@Observable
final class PadNavigation {
    enum Tab: String, Hashable { case statistics, runs }

    var tab: Tab = .statistics
    /// Set by the root, so the menu bar can ask for a fresh Health read.
    @ObservationIgnored var refresh: () -> Void = {}
}

struct PadRootView: View {

    @State private var navigation = PadNavigation()
    @State private var store: StatisticsStore
    @SceneStorage("pad.tab") private var savedTab: PadNavigation.Tab = .statistics
    @SceneStorage("pad.range") private var savedRange: StatisticsRange = .threeMonths
    @Environment(\.scenePhase) private var scenePhase

    init() {
        _store = State(initialValue: StatisticsStore())
    }

    #if DEBUG
    /// Previews pass a store that's already filled.
    init(store: StatisticsStore) {
        _store = State(initialValue: store)
    }
    #endif

    var body: some View {
        TabView(selection: $navigation.tab) {
            Tab("Statistics", systemImage: "chart.xyaxis.line", value: PadNavigation.Tab.statistics) {
                StatisticsView()
            }
            Tab("Runs", systemImage: "figure.run", value: PadNavigation.Tab.runs) {
                PadRunsView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .environment(store)
        .environment(navigation)
        .focusedSceneValue(navigation)
        .onAppear {
            navigation.tab = savedTab
            store.range = savedRange
            let args = ProcessInfo.processInfo.arguments
            if args.contains("-runs") { navigation.tab = .runs }
            if let i = args.firstIndex(of: "-range"), let r = StatisticsRange(rawValue: args[i + 1]) { store.range = r }
            navigation.refresh = { [store] in Task { await store.refresh() } }
        }
        .onChange(of: navigation.tab) { _, tab in savedTab = tab }
        .onChange(of: store.range) { _, range in savedRange = range }
        .task {
            // Pushes an earlier version scheduled on this iPad.
            NotificationScheduler.shared.cancelDailyPushes()
            await store.refresh()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.refresh() } }
        }
    }
}

/// The iPad's menu bar commands and their keyboard shortcuts. On iPhone no
/// scene offers a `PadNavigation`, so they stay disabled there.
struct PadCommands: Commands {

    @FocusedValue(PadNavigation.self) private var navigation

    var body: some Commands {
        CommandGroup(before: .sidebar) {
            Button("Statistics") { navigation?.tab = .statistics }
                .keyboardShortcut("1")
                .disabled(navigation == nil)
            Button("Runs") { navigation?.tab = .runs }
                .keyboardShortcut("2")
                .disabled(navigation == nil)
            Divider()
            Button("Refresh from Health") { navigation?.refresh() }
                .keyboardShortcut("r")
                .disabled(navigation == nil)
            Divider()
        }
    }
}

#if DEBUG
#Preview("iPad") {
    PadRootView(store: .preview)
        .environment(PreviewProfileStore.populated)
        .environment(PreviewAppleSignInService.signedIn)
        .environment(HealthKitService.shared)
        .environment(NotificationScheduler.shared)
        .environment(TrainingPlanStore.shared)
}
#endif
