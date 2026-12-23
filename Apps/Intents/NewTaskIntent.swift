import AppIntents
import OrganaiserCore

/// Opens the dialog for a new Task on the iPhone from Siri, the Action Button, Control Center or Shortcuts. Compiled
/// into the app and the widget extension (the Control Center control needs the type); `perform()` always runs in the
/// app.
struct NewTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "New Task"
    static let description = IntentDescription("Opens Organaiser with the dialog to write a new Task.")
    // `supportedModes` replaces it from iOS 26; the app still supports iOS 18.
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        NewTaskLauncher.shared.requestStart()
        return .result()
    }
}
