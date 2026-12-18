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
    }

    static let shortcutTileColor: ShortcutTileColor = .orange
}
