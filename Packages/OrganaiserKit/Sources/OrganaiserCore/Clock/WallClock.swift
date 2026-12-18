import Foundation
import Synchronization

/// The current time and the user's time zone, injected so commands and tests agree on "now".
/// (Named `WallClock` to stay clear of the standard library's `Clock`.)
public protocol WallClock: Sendable {
    var now: Date { get }
    var timeZone: TimeZone { get }
}

/// The real clock of the device.
public struct SystemWallClock: WallClock {
    public init() {}
    public var now: Date { Date() }
    public var timeZone: TimeZone { .current }
}

/// A clock that stands still until a test moves it.
public final class FixedWallClock: WallClock {
    private let state: Mutex<(now: Date, timeZone: TimeZone)>

    public init(now: Date, timeZone: TimeZone = TimeZone(identifier: "Europe/Moscow") ?? .gmt) {
        state = Mutex((now, timeZone))
    }

    public var now: Date { state.withLock { $0.now } }
    public var timeZone: TimeZone { state.withLock { $0.timeZone } }

    /// Moves the clock forward (or back) by `interval` seconds.
    public func advance(by interval: TimeInterval) {
        state.withLock { $0.now.addTimeInterval(interval) }
    }
}
