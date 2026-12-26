import AppIntents
import OrganaiserCore

/// Starts a dictation on the iPhone from Siri, the Action Button, Control Center or Shortcuts: the same as holding
/// the button at the bottom of the app. iOS lets an app use the microphone only in the foreground, so the intent opens
/// Organaiser, and quick entry records until the user ends it. What was said becomes a Note, with the Tasks and Events
/// found in it. Compiled into the app and the widget extension (the Control Center control needs the type);
/// `perform()` always runs in the app.
struct StartCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Capture"
    static let description = IntentDescription(
        "Opens Organaiser and records what you say. It becomes a Note, with the Tasks and Events found in it.")
    // `supportedModes` replaces it from iOS 26; the app still supports iOS 18.
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Launcher.capture.requestStart()
        return .result()
    }
}
