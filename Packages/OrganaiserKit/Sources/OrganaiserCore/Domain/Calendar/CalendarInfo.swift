/// One of the user's external calendars (iCloud, Google through the system account, …) as EventKit reports it.
public struct CalendarInfo: Identifiable, Hashable, Codable, Sendable {
    /// The calendar's identifier on this device (EventKit `calendarIdentifier`).
    public var id: String
    public var title: String
    /// The color the user gave the calendar; Events are drawn in it.
    public var color: CalendarColor
    /// False for read-only calendars (subscriptions, birthdays): Events in them cannot be changed.
    public var isWritable: Bool

    public init(id: String, title: String, color: CalendarColor, isWritable: Bool) {
        self.id = id
        self.title = title
        self.color = color
        self.isWritable = isWritable
    }
}

/// An sRGB color with components from 0 to 1, independent of AppKit and UIKit.
public struct CalendarColor: Hashable, Codable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// The color used when a calendar reports none.
    public static let gray = CalendarColor(red: 0.6, green: 0.6, blue: 0.6)
}
