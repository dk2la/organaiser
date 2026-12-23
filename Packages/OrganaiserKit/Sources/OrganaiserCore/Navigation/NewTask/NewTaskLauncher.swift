import Foundation
import Observation

/// The link that opens the dialog for a new Task: `organaiser://new-task`. The iPhone Home Screen widget opens it.
public enum NewTaskLink {
    private static let host = "new-task"

    public static var url: URL {
        // A fixed scheme and host always form a valid URL.
        // swiftlint:disable:next force_unwrapping
        URL(string: "\(TaskLink.scheme)://\(host)")!
    }

    public static func isNewTaskLink(_ url: URL) -> Bool {
        url.scheme?.lowercased() == TaskLink.scheme && url.host()?.lowercased() == host
    }
}

/// Opens the dialog for a new Task from outside the app: the iPhone App Intent (Siri, Action Button, Control Center)
/// or the link of the widget. The request waits until the app takes it with
/// `TaskActionsModel.startNewTask(ifRequestedBy:)`, so one made while the app is still launching is not lost.
@MainActor
@Observable
public final class NewTaskLauncher {
    /// The app's launcher: the App Intent has no other way to reach the app.
    public static let shared = NewTaskLauncher()

    /// True from a request until the app takes it.
    public private(set) var hasPendingStart = false

    public init() {}

    /// Asks the app to open the dialog.
    public func requestStart() {
        hasPendingStart = true
    }

    /// Asks for the dialog when `url` is the link for it; false for any other link.
    @discardableResult
    public func open(_ url: URL) -> Bool {
        guard NewTaskLink.isNewTaskLink(url) else { return false }
        requestStart()
        return true
    }

    /// Takes the pending request: true once per request.
    func takePendingStart() -> Bool {
        defer { hasPendingStart = false }
        return hasPendingStart
    }
}
