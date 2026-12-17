import OrganaiserCore
import OrganaiserMCP
import SwiftUI

@main
struct OrganaiserMacApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: MacAppDelegate
    @Environment(\.scenePhase) private var scenePhase
    private let commands: CommandLayer
    @State private var captureSettings = CaptureSettingsModel.live()
    @State private var agentAccess: AgentAccessModel
    @State private var notificationSettings: NotificationSettingsModel

    init() {
        let commands = AppDependencies.makeCommandLayer()
        self.commands = commands
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let agentAccess = AgentAccessModel(commands: commands, version: version)
        _agentAccess = State(initialValue: agentAccess)
        // The MCP server runs while the app runs, if the user left Agent access on.
        _Concurrency.Task { await agentAccess.restore() }
        let notifier = AppDependencies.makePlannedDateNotifier(commands: commands)
        _notificationSettings = State(initialValue: NotificationSettingsModel(notifier: notifier))
        _Concurrency.Task { await notifier.run() }
    }

    var body: some Scene {
        WindowGroup {
            MacShell(commands: commands)
                .opensTaskLinks(commands: commands)
                .onChange(of: scenePhase) {
                    if scenePhase == .active { _Concurrency.Task { await AppDependencies.syncNow() } }
                }
        }
        .commands { OrganaiserCommands() }
        Settings {
            TabView {
                CaptureSettingsView(settings: captureSettings)
                    .tabItem { Label("Capture", systemImage: "mic") }
                AgentAccessSettingsView(access: agentAccess)
                    .tabItem { Label("Agent access", systemImage: "point.3.connected.trianglepath.dotted") }
                NotificationSettingsView(settings: notificationSettings)
                    .tabItem { Label("Notifications", systemImage: "bell") }
            }
            .frame(minWidth: 520, minHeight: 440)
        }
    }
}

/// Registers for the pushes CloudKit sends when another device changed Tracker data.
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if AppDependencies.syncsWithICloud { NSApplication.shared.registerForRemoteNotifications() }
    }
}

/// The Mac window: a sidebar with one item per Area and the selected Area on the right.
/// Its `AppNavigator` lets the menu commands switch Areas and create items.
struct MacShell: View {
    let commands: CommandLayer
    @State private var navigator = AppNavigator(selectedArea: .calendar)
    @State private var path = NavigationPath()

    var body: some View {
        NavigationSplitView {
            List(Area.allCases, selection: $navigator.selectedArea) { area in
                Label(area.title, systemImage: area.systemImage)
                    .tag(area)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 200)
        } detail: {
            if let selection = navigator.selectedArea {
                // A stack per Area, so screens such as Projects can open further screens.
                NavigationStack(path: $path) {
                    AreaView(area: selection, commands: commands)
                }
                .id(selection)
            }
        }
        .environment(navigator)
        .focusedSceneValue(\.appNavigator, navigator)
        .onChange(of: navigator.selectedArea) { path = NavigationPath() }
        .onChange(of: navigator.request) {
            // A new item or Go to Task Key starts from the Area's own screen.
            if navigator.request != nil { path = NavigationPath() }
        }
    }
}

/// The menu bar commands. Every shortcut comes from `AppAction`, the app's one list of shortcuts.
struct OrganaiserCommands: Commands {
    @FocusedValue(\.appNavigator) private var navigator
    @FocusedValue(\.calendarNavigation) private var calendar

    var body: some Commands {
        // File: create items (replaces New Window: the app works in one window).
        CommandGroup(replacing: .newItem) {
            request(.newTask, action: .newTask)
            request(.newNote, action: .newNote)
            request(.newEvent, action: .newEvent)
        }
        // View: switch Areas, in sidebar order.
        CommandGroup(before: .sidebar) {
            ForEach(Area.allCases) { area in
                Button(area.title) { navigator?.show(area) }
                    .keyboardShortcut(.showArea(area))
                    .disabled(navigator == nil)
            }
            Divider()
        }
        CommandMenu("Go") {
            Button(AppAction.showToday.title) { calendar?.showToday() }
                .keyboardShortcut(.showToday)
                .disabled(calendar == nil)
            Button("\(AppAction.showPrevious.title) \(calendar?.unit ?? "Week")") { calendar?.showPrevious() }
                .keyboardShortcut(.showPrevious)
                .disabled(calendar == nil)
            Button("\(AppAction.showNext.title) \(calendar?.unit ?? "Week")") { calendar?.showNext() }
                .keyboardShortcut(.showNext)
                .disabled(calendar == nil)
            Divider()
            request(.goToTaskKey, action: .goToTaskKey)
        }
    }

    private func request(_ request: AreaRequest, action: AppAction) -> some View {
        Button(action.title) { navigator?.perform(request) }
            .keyboardShortcut(action)
            .disabled(navigator == nil)
    }
}
