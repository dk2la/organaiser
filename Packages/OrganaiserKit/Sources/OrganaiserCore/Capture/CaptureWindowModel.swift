import Observation

/// The Mac Capture window, opened from any app by the global hotkey or the menu bar icon.
/// It runs the same Capture flow as the Capture screen and starts recording as soon as it opens.
/// The app shows or hides the window when `isOpen` changes.
@MainActor
@Observable
public final class CaptureWindowModel {
    /// The Capture flow shown in the window.
    public let capture: CaptureModel
    /// True while the window is shown.
    public private(set) var isOpen = false

    public init(capture: CaptureModel) {
        self.capture = capture
    }

    /// Shows the window and starts recording, unless a recording or its Proposals are under way.
    public func open() async {
        isOpen = true
        await capture.startRecording()
    }

    /// The global hotkey: opens the window and records; pressed again while recording, it stops
    /// and makes Proposals, so a Capture is one press to start and one to finish.
    public func hotkeyPressed() async {
        if isOpen, capture.isRecording {
            await capture.stopRecording()
        } else {
            await open()
        }
    }

    /// Hides the window. A recording still going is stopped and made into Proposals, so nothing
    /// said is lost: they wait on the Capture screen.
    public func close() async {
        isOpen = false
        await capture.stopRecording()
    }
}
