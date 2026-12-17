import Foundation

/// A local notification to show at `fireDate`.
public struct PlannedNotification: Hashable, Sendable {
    /// Every Planned-date notification id starts with this, so rescheduling can leave other notifications alone.
    public static let idPrefix = "planned-date-"

    /// Stable per day, so rescheduling replaces the day's notification.
    public var id: String
    public var day: Day
    public var fireDate: Date
    public var title: String
    public var body: String

    public init(id: String, day: Day, fireDate: Date, title: String, body: String) {
        self.id = id
        self.day = day
        self.fireDate = fireDate
        self.title = title
        self.body = body
    }
}

/// The boundary to the system's local notifications (UserNotifications in the apps, a fake in tests).
public protocol NotificationScheduler: Sendable {
    /// Asks the user to allow notifications (the system shows its prompt only the first time).
    /// Returns whether notifications are allowed.
    @discardableResult
    func requestAuthorization() async -> Bool
    /// Replaces every pending Planned-date notification with `notifications`.
    func replacePlannedNotifications(with notifications: [PlannedNotification]) async
}

/// A `NotificationScheduler` that only remembers what it was asked to do, for tests and previews.
public actor InMemoryNotificationScheduler: NotificationScheduler {
    /// The scheduled notifications, earliest first.
    public private(set) var pending: [PlannedNotification] = []
    /// How often permission was asked for.
    public private(set) var authorizationRequests = 0
    private let allowsNotifications: Bool

    public init(allowsNotifications: Bool = true) {
        self.allowsNotifications = allowsNotifications
    }

    public func requestAuthorization() async -> Bool {
        authorizationRequests += 1
        return allowsNotifications
    }

    public func replacePlannedNotifications(with notifications: [PlannedNotification]) async {
        pending = notifications.sorted { $0.fireDate < $1.fireDate }
    }

    /// Waits (up to `timeout` seconds) until `condition` holds for the pending notifications and returns them.
    public func waitForPending(
        timeout: TimeInterval = 2, until condition: @Sendable ([PlannedNotification]) -> Bool
    ) async -> [PlannedNotification] {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(pending), Date() < deadline {
            try? await _Concurrency.Task.sleep(for: .milliseconds(10))
        }
        return pending
    }
}
