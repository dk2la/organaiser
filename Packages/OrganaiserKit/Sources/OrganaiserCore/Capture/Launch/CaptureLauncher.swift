import Foundation
import Observation

/// The link that starts a Capture: `organaiser://capture`. The iPhone Home Screen widget opens it.
public enum CaptureLink {
    private static let host = "capture"

    /// The link to start a Capture.
    public static var url: URL {
        // A fixed scheme and host always form a valid URL.
        // swiftlint:disable:next force_unwrapping
        URL(string: "\(TaskLink.scheme)://\(host)")!
    }

    /// True when `url` is the Capture link.
    public static func isCaptureLink(_ url: URL) -> Bool {
        url.scheme?.lowercased() == TaskLink.scheme && url.host()?.lowercased() == host
    }
}

/// Starts a Capture from outside the Capture screen: the iPhone App Intent (Siri, Action Button,
/// Control Center) or the Capture link. The request waits until the Capture screen is on screen
/// and takes it with `CaptureModel.startRecording(ifRequestedBy:)`, so a request made while the
/// app is still launching is not lost.
@MainActor
@Observable
public final class CaptureLauncher {
    /// The app's launcher: the App Intent has no other way to reach the Capture screen.
    public static let shared = CaptureLauncher()

    /// True from a request until the Capture screen takes it.
    public private(set) var hasPendingStart = false

    public init() {}

    /// Asks the Capture screen to start recording.
    public func requestStart() {
        hasPendingStart = true
    }

    /// Requests a start when `url` is the Capture link; false for any other link.
    @discardableResult
    public func open(_ url: URL) -> Bool {
        guard CaptureLink.isCaptureLink(url) else { return false }
        requestStart()
        return true
    }

    /// Takes the pending request: true once per request.
    func takePendingStart() -> Bool {
        defer { hasPendingStart = false }
        return hasPendingStart
    }
}

extension CaptureModel {
    /// Starts recording when `launcher` has a pending request, and takes the request.
    public func startRecording(ifRequestedBy launcher: CaptureLauncher) async {
        guard launcher.takePendingStart() else { return }
        await startRecording()
    }
}
