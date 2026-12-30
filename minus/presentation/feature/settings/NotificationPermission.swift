//
//  NotificationPermission.swift
//  minus
//

import UIKit
import UserNotifications

/// Whether iOS lets the app remind the user about upcoming charges.
enum NotificationPermission {
    case notAsked, on, off

    init(_ status: UNAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notAsked
        case .denied: self = .off
        default: self = .on
        }
    }

    static func current() async -> NotificationPermission {
        NotificationPermission(
            await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        )
    }

    /// iOS asks only once. After that the switch lives in the Settings app,
    /// so that is where the user is taken.
    @MainActor
    func change() async {
        if self == .notAsked {
            _ = try? await UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound, .badge])
        } else if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            await UIApplication.shared.open(url)
        }
    }
}
