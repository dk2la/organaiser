import AppIntents
import OrganaiserCore

/// Starts a Capture on the iPhone from Siri, the Action Button, Control Center or Shortcuts.
/// iOS lets an app use the microphone only in the foreground, so the intent opens Organaiser on the
/// Capture tab and recording starts there; the user taps Stop when done and the Proposals wait in
/// the Capture tab to be confirmed. Compiled into the app and the widget extension (the Control
/// Center control needs the type); `perform()` always runs in the app.
struct StartCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Capture"
    static let description = IntentDescription(
        "Opens Organaiser and starts recording a Capture. Its Proposals wait in the Capture tab to be confirmed.")
    // `supportedModes` replaces it from iOS 26; the app still supports iOS 18.
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        CaptureLauncher.shared.requestStart()
        return .result()
    }
}
