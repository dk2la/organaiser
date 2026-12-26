import Foundation

/// What quick entry needs of this device. The defaults keep nothing after the app quits and cannot record.
public struct QuickEntryTools: Sendable {
    public var unfinished: any UnfinishedTextStore
    public var recorder: (any AudioRecorder)?
    public var transcriber: (any SpeechTranscriber)?
    /// What the user calls this device. A Note dictated without a network names it to the other devices.
    public var deviceName: String
    /// Whether the Note of a dictation is shown once the user ended it, with what was found in it. The iPhone does: it
    /// shows one screen at a time. On the Mac the user stays where they are.
    public var showsDictations: Bool

    public init(
        unfinished: any UnfinishedTextStore = InMemoryUnfinishedTextStore(), recorder: (any AudioRecorder)? = nil,
        transcriber: (any SpeechTranscriber)? = nil, deviceName: String = "", showsDictations: Bool = false
    ) {
        self.unfinished = unfinished
        self.recorder = recorder
        self.transcriber = transcriber
        self.deviceName = deviceName
        self.showsDictations = showsDictations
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
