import Foundation

/// What quick entry needs of this device. The defaults keep nothing after the app quits and cannot record.
public struct QuickEntryTools: Sendable {
    public var unfinished: any UnfinishedTextStore
    public var recorder: (any AudioRecorder)?
    public var transcriber: (any SpeechTranscriber)?
    /// What the user calls this device. A Note dictated without a network names it to the other devices.
    public var deviceName: String

    public init(
        unfinished: any UnfinishedTextStore = InMemoryUnfinishedTextStore(), recorder: (any AudioRecorder)? = nil,
        transcriber: (any SpeechTranscriber)? = nil, deviceName: String = ""
    ) {
        self.unfinished = unfinished
        self.recorder = recorder
        self.transcriber = transcriber
        self.deviceName = deviceName
    }
}

/// Where this device keeps the text that was left in quick entry. It does not sync.
public protocol UnfinishedTextStore: Sendable {
    func load() -> String
    /// Replaces what is kept; an empty text removes it.
    func save(_ text: String)
}

/// An `UnfinishedTextStore` kept in memory, for tests, previews and the demo.
public final class InMemoryUnfinishedTextStore: UnfinishedTextStore, @unchecked Sendable {
    private let lock = NSLock()
    private var text: String

    public init(_ text: String = "") { self.text = text }

    public func load() -> String { lock.withLock { text } }

    public func save(_ text: String) { lock.withLock { self.text = text } }
}

/// Keeps the text in `UserDefaults` on this device.
public struct UserDefaultsUnfinishedTextStore: UnfinishedTextStore, @unchecked Sendable {
    private static let key = "unfinishedQuickEntry"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func load() -> String { defaults.string(forKey: Self.key) ?? "" }

    public func save(_ text: String) { defaults.set(text.isEmpty ? nil : text, forKey: Self.key) }
}

/// An Event read from what the user wrote in quick entry in the Calendar.
public struct QuickEvent: Sendable {
    public var command: CreateEvent
    /// When it is, e.g. "Tomorrow, 15:00 – 16:00"; shown while the user writes.
    public var summary: String?

    public init(_ command: CreateEvent, summary: String? = nil) {
        self.command = command
        self.summary = summary
    }

    /// An all-day Event today, for a text that says nothing about the time.
    static func today(titled title: String, now: Date, timeZone: TimeZone) -> QuickEvent {
        let day = Day(containing: now, in: timeZone)
        return QuickEvent(CreateEvent(
            calendarID: nil, title: title, start: day.start(in: timeZone), end: day.adding(days: 1).start(in: timeZone),
            isAllDay: true))
    }
}
