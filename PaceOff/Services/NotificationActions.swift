// NotificationActions.swift
// The "Just 10 minutes" button on the afternoon push. It opens the app on
// Today, where the runner sees the day change, and keeps the choice
// (`MinimumDay`) before that, so a cold launch works the day out with it.

import Foundation
import UserNotifications

final class NotificationActions: NSObject, UNUserNotificationCenterDelegate, Sendable {

    static let shared = NotificationActions()

    /// The category of a push that offers the minimum.
    static let minimumCategory = "paceoff.offersMinimum"
    private static let minimumAction = "paceoff.minimum"

    /// Call before launch finishes, or iOS drops the tap that opened the app.
    func register() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let action = UNNotificationAction(identifier: Self.minimumAction,
                                          title: String(localized: "Just 10 minutes"),
                                          options: [.foreground])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.minimumCategory, actions: [action], intentIdentifiers: [])
        ])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        // A push left on the Lock Screen overnight is about another day.
        if response.actionIdentifier == Self.minimumAction, AppGroup.isRunnerSetUp,
           Calendar.current.isDateInToday(response.notification.date) {
            MinimumDay.save(true, in: AppGroup.sharedDefaults)
            NotificationCenter.default.post(name: .paceOffOpenToday, object: nil)
            NotificationCenter.default.post(name: .paceOffMinimumChosen, object: nil)
        }
        // Today shows the run with its note.
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           response.notification.request.identifier == NotificationScheduler.runReviewId {
            NotificationCenter.default.post(name: .paceOffOpenToday, object: nil)
        }
        completionHandler()
    }
}
