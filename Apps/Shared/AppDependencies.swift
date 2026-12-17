import OrganaiserCore

/// The composition root shared by both apps: picks the adapters behind the command layer.
enum AppDependencies {
    /// The command layer the app runs on. Tracker data stays in memory until CloudKit sync lands (#7).
    static func makeCommandLayer() -> CommandLayer {
        CommandLayer(store: InMemoryTrackerStore(), clock: SystemWallClock())
    }
}
