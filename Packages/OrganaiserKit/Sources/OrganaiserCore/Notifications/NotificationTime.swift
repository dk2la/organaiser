import Foundation

/// A time of day (hour and minute) at which the morning Planned-date notification fires.
public struct NotificationTime: Hashable, Codable, Sendable {
    /// 0...23.
    public var hour: Int
    /// 0...59.
    public var minute: Int

    public init(hour: Int, minute: Int) {
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    /// 09:00, the time used until the user picks another.
    public static let defaultMorning = NotificationTime(hour: 9, minute: 0)

    /// This time on `day` in `timeZone`.
    public func date(on day: Day, in timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = DateComponents(year: day.year, month: day.month, day: day.day, hour: hour, minute: minute)
        return calendar.date(from: components) ?? day.start(in: timeZone)
    }
}

/// Where the user's notification time is kept between launches.
public protocol NotificationTimeStore: Sendable {
    func load() -> NotificationTime
    func save(_ time: NotificationTime)
}

/// A `NotificationTimeStore` kept in memory, for tests and previews.
public final class InMemoryNotificationTimeStore: NotificationTimeStore, @unchecked Sendable {
    private let lock = NSLock()
    private var time: NotificationTime

    public init(_ time: NotificationTime = .defaultMorning) {
        self.time = time
    }

    public func load() -> NotificationTime {
        lock.withLock { time }
    }

    public func save(_ time: NotificationTime) {
        lock.withLock { self.time = time }
    }
}

/// Keeps the notification time in `UserDefaults` on this device.
public struct UserDefaultsNotificationTimeStore: NotificationTimeStore, @unchecked Sendable {
    private static let hourKey = "plannedDateNotification.hour"
    private static let minuteKey = "plannedDateNotification.minute"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> NotificationTime {
        guard defaults.object(forKey: Self.hourKey) != nil else { return .defaultMorning }
        return NotificationTime(
            hour: defaults.integer(forKey: Self.hourKey), minute: defaults.integer(forKey: Self.minuteKey))
    }

    public func save(_ time: NotificationTime) {
        defaults.set(time.hour, forKey: Self.hourKey)
        defaults.set(time.minute, forKey: Self.minuteKey)
    }
}
