// WatchDayReceiver.swift
// The watch's side of `WatchDaySender`: takes the day the iPhone worked
// out, keeps it in this watch's App Group for the app and its
// complications, and redraws them.

import Foundation
import Observation
import WatchConnectivity
import WidgetKit

@MainActor
@Observable
public final class WatchDayReceiver: NSObject {

    public static let shared = WatchDayReceiver()

    /// The last day the phone sent, whichever date that was: read it
    /// through `WatchDay.asOf`.
    public private(set) var day: WatchDay?
    /// The last run recorded on this watch.
    public private(set) var lastRun: RunRecord?

    private override init() {
        super.init()
        day = WatchDay.load(from: AppGroup.sharedDefaults)
        lastRun = WatchDay.loadLastRun(from: AppGroup.sharedDefaults)
    }

    public func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Keeps the app awake during a background delivery until everything
    /// waiting has reached the delegate, for ten seconds at most.
    public func finishPendingDeliveries() async {
        for _ in 0..<50 {
            try? await Task.sleep(for: .milliseconds(200))
            if Task.isCancelled { return }
            if WCSession.default.activationState == .activated, !WCSession.default.hasContentPending { return }
        }
    }

    /// A run just recorded here, so today counts as done before the phone
    /// has read it from Health.
    public func keep(_ run: RunRecord) {
        lastRun = run
        WatchDay.saveLastRun(run, to: AppGroup.sharedDefaults)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func apply(_ message: WatchDay.Message) {
        switch message {
        case .day(let day):
            guard day != self.day else { return }
            self.day = day
            day.save(to: AppGroup.sharedDefaults)
        case .erase:
            day = nil
            lastRun = nil
            AppGroup.eraseAll(defaults: AppGroup.sharedDefaults, containerURL: AppGroup.containerURL)
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    nonisolated private func take(_ context: [String: Any]) {
        guard let message = WatchDay.message(from: context) else { return }
        Task { @MainActor in self.apply(message) }
    }
}

extension WatchDayReceiver: WCSessionDelegate {
    nonisolated public func session(_ session: WCSession,
                                    activationDidCompleteWith activationState: WCSessionActivationState,
                                    error: (any Error)?) {
        take(session.receivedApplicationContext)
    }

    nonisolated public func session(_ session: WCSession,
                                    didReceiveApplicationContext applicationContext: [String: Any]) {
        take(applicationContext)
    }
}
