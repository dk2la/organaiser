import Foundation
import Observation

/// A link that starts something in the app from outside, e.g. `organaiser://capture`. The iPhone Home Screen widgets
/// open them.
public struct LaunchLink: Hashable, Sendable {
    /// Starts a Capture.
    public static let capture = LaunchLink(host: "capture")
    /// Opens the dialog for a new Task.
    public static let newTask = LaunchLink(host: "new-task")

    private let host: String

    public var url: URL {
        // A fixed scheme and host always form a valid URL.
        // swiftlint:disable:next force_unwrapping
        URL(string: "\(TaskLink.scheme)://\(host)")!
    }

    public func matches(_ url: URL) -> Bool {
        url.scheme?.lowercased() == TaskLink.scheme && url.host()?.lowercased() == host
    }
}

/// Starts a Capture or the dialog for a new Task from outside its screen: by the iPhone App Intent (Siri, Action
/// Button, Control Center) or the link of the widget. The request waits until the screen takes it with
/// `CaptureModel.startRecording(ifRequestedBy:)` or `TaskActionsModel.startNewTask(ifRequestedBy:)`, so one made while
/// the app is still launching is not lost.
@MainActor
@Observable
public final class Launcher {
    /// The app's launchers: the App Intents have no other way to reach the app.
    public static let capture = Launcher(for: .capture)
    public static let newTask = Launcher(for: .newTask)

    /// True from a request until the app takes it.
    public private(set) var hasPendingStart = false
    @ObservationIgnored private let link: LaunchLink

    public init(for link: LaunchLink) {
        self.link = link
    }

    public func requestStart() {
        hasPendingStart = true
    }

    /// Requests a start when `url` is the link for it; false for any other link.
    @discardableResult
    public func open(_ url: URL) -> Bool {
        guard link.matches(url) else { return false }
        requestStart()
        return true
    }

    /// Takes the pending request: true once per request.
    func takePendingStart() -> Bool {
        defer { hasPendingStart = false }
        return hasPendingStart
    }
}
