import Foundation
import LocalAuthentication
import Observation
import UserNotifications

/// Reminders are off until asked for, and permission is requested only at that moment.
@MainActor
enum Reminders {
    private static let daily = "daily-reading", weekly = "weekly-review"

    /// - Returns: false when iOS has notifications switched off for the app.
    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func schedule(_ preferences: Preferences) {
        let centre = UNUserNotificationCenter.current()
        centre.removePendingNotificationRequests(withIdentifiers: [daily, weekly])
        if preferences.dailyReminder {
            let content = UNMutableNotificationContent()
            content.title = "Time to read"
            content.body = "Your book is where you left it."
            let time = DateComponents(hour: preferences.reminderMinute / 60, minute: preferences.reminderMinute % 60)
            centre.add(UNNotificationRequest(identifier: daily, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: true)))
        }
        if preferences.weeklyReview {
            let content = UNMutableNotificationContent()
            content.title = "Revisit what you marked"
            content.body = "A few passages from your notebook are ready to read again."
            let time = DateComponents(hour: 10, minute: 0, weekday: 1)
            centre.add(UNNotificationRequest(identifier: weekly, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: true)))
        }
    }
}

/// Optional Face ID, Touch ID or passcode lock over the whole app.
@MainActor @Observable
final class AppLock {
    private(set) var isLocked: Bool
    @ObservationIgnored private var isAsking = false

    init(isEnabled: Bool) { isLocked = isEnabled }

    static var isSupported: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) }

    func lock() { isLocked = true }

    func unlock() async {
        guard isLocked, !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        if await Self.authenticate(reason: "Unlock your library and notes") { isLocked = false }
    }

    static func authenticate(reason: String) async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}
