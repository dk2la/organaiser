import AppIntents

/// The App Shortcuts iOS offers without any setup: Siri phrases, Spotlight, the Shortcuts app and
/// the Action Button (Settings > Action Button > Shortcut).
struct OrganaiserShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartCaptureIntent(),
            phrases: [
                "Capture in \(.applicationName)",
                "Start a Capture in \(.applicationName)",
                "New \(.applicationName) Capture"
            ],
            shortTitle: "Capture",
            systemImageName: "mic"
        )
        AppShortcut(
            intent: NewTaskIntent(),
            phrases: [
                "New Task in \(.applicationName)",
                "New \(.applicationName) Task",
                "Create a Task in \(.applicationName)",
                "Add a Task in \(.applicationName)",
                "Add a Task to \(.applicationName)"
            ],
            shortTitle: "New Task",
            systemImageName: "plus"
        )
    }

    static let shortcutTileColor: ShortcutTileColor = .orange
}
