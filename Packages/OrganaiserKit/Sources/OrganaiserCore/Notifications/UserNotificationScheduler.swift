#if canImport(UserNotifications)
import Foundation
@preconcurrency import UserNotifications

/// The production notification scheduler: local notifications through UserNotifications.
/// Not unit-tested (it needs the system's permission); keep it a thin mapping.
public struct UserNotificationScheduler: NotificationScheduler {
    public init() {}

    private var center: UNUserNotificationCenter { .current() }

    @discardableResult
    public func requestAuthorization() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    public func replacePlannedNotifications(with notifications: [PlannedNotification]) async {
        let pendingIDs = await center.pendingNotificationRequests().map(\.identifier)
        let plannedIDs = pendingIDs.filter { $0.hasPrefix(PlannedNotification.idPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: plannedIDs)
        for notification in notifications {
            let content = UNMutableNotificationContent()
            content.title = notification.title
            content.body = notification.body
            content.sound = .default
            // Calendar components (not a time interval), so the notification keeps its wall-clock time.
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .current
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: notification.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(identifier: notification.id, content: content, trigger: trigger)
            try? await center.add(request)
        }
    }
}
#endif
