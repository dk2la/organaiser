/// A page of the app's settings, which open in the main window.
public enum SettingsPage: String, Hashable, Sendable, CaseIterable, Identifiable {
    case hotkeys
    case voice
    case agentAccess
    case notifications

    public var id: Self { self }

    public var title: String {
        switch self {
        case .hotkeys: "Hotkeys"
        case .voice: "Voice and AI"
        case .agentAccess: "Agent access"
        case .notifications: "Notifications"
        }
    }

    public var systemImage: String {
        switch self {
        case .hotkeys: "keyboard"
        case .voice: "mic"
        case .agentAccess: "point.3.connected.trianglepath.dotted"
        case .notifications: "bell"
        }
    }

    /// Other words the command palette finds the page by.
    var otherWords: [String] {
        let own = switch self {
        case .hotkeys: ["Shortcuts", "Keyboard"]
        case .voice: ["Capture", "API keys", "Model", "OpenRouter", "Speech to text", "Dictation"]
        case .agentAccess: ["MCP", "Claude", "Server"]
        case .notifications: ["Reminders", "Morning"]
        }
        return own + ["Settings", "Preferences"]
    }
}

extension AppNavigator {
    /// The settings page the user sees.
    public var settingsPage: SettingsPage? {
        if case .settings(let page)? = path.last { page } else { nil }
    }

    /// Opens the settings over whatever the user is looking at, or turns to another page of them. Going back returns
    /// there.
    public func open(settings page: SettingsPage) {
        guard let area = selectedArea else { return }
        let below = path.prefix { if case .settings = $0 { false } else { true } }
        setPath(below + [.settings(page)], over: area)
    }
}
