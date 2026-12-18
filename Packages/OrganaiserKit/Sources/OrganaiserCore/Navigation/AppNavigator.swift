import Observation

/// Something a menu command asks an Area to do once it is shown.
public enum AreaRequest: Hashable, Sendable {
    case newTask
    case newNote
    case newEvent
    case goToTaskKey

    /// The Area that handles the request.
    public var area: Area {
        switch self {
        case .newTask, .goToTaskKey: .tracker
        case .newNote: .notes
        case .newEvent: .calendar
        }
    }
}

/// Which Area a Mac window shows, and the request a menu command left for it. Menu commands
/// call `show(_:)` or `perform(_:)`; the Area's screen calls `take(_:)` when it appears or
/// when a request arrives, so a request made from another Area is handled after the switch.
@MainActor
@Observable
public final class AppNavigator {
    public var selectedArea: Area?
    public private(set) var request: AreaRequest?

    public init(selectedArea: Area? = .calendar) {
        self.selectedArea = selectedArea
    }

    public func show(_ area: Area) {
        selectedArea = area
    }

    /// Opens the request's Area and leaves the request for it. A newer request replaces an older one.
    public func perform(_ request: AreaRequest) {
        selectedArea = request.area
        self.request = request
    }

    /// True (once) if `request` is pending; it is then cleared.
    public func take(_ request: AreaRequest) -> Bool {
        guard self.request == request else { return false }
        self.request = nil
        return true
    }
}
