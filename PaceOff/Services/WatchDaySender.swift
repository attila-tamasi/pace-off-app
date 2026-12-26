// WatchDaySender.swift
// Sends the day to our watch app. The App Group doesn't reach the watch, so
// each refresh hands its `WatchDay` over through WatchConnectivity's
// application context: the system delivers the latest one when the watch is
// next around, and replaces any older one still waiting.

import Foundation
import WatchConnectivity
import os

@MainActor
public final class WatchDaySender: NSObject {

    public static let shared = WatchDaySender()

    /// The latest message, kept so a watch that's paired, switched to or
    /// given the app later still gets it.
    private var latest: WatchDay.Message?
    private let log = Logger(subsystem: "com.paceoff.app", category: "WatchDay")

    private override init() { super.init() }

    /// Called at launch, foreground or background, before any refresh ends.
    public func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    public func send(_ day: WatchDay) {
        latest = .day(day)
        flush()
    }

    /// For "Delete my data" and sign-out: the watch forgets the runner too.
    public func erase() {
        latest = .erase
        flush()
    }

    private func flush() {
        guard let latest, WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        do {
            try session.updateApplicationContext(WatchDay.context(for: latest))
        } catch {
            log.error("Sending the day to the watch failed: \(String(describing: error), privacy: .public)")
        }
    }
}

extension WatchDaySender: WCSessionDelegate {
    nonisolated public func session(_ session: WCSession,
                                    activationDidCompleteWith activationState: WCSessionActivationState,
                                    error: (any Error)?) {
        Task { @MainActor in self.flush() }
    }

    /// The runner paired a watch, or installed the app on it.
    nonisolated public func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.flush() }
    }

    nonisolated public func sessionDidBecomeInactive(_ session: WCSession) {}

    /// The runner switched watches: connect to the new one.
    nonisolated public func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
