import OrganaiserCore
import OrganaiserDesign
import OrganaiserMCP
import SwiftUI

@main
struct OrganaiserMacApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: MacAppDelegate
    @Environment(\.scenePhase) private var scenePhase
    private let commands: CommandLayer
    /// Where the user is. Kept here, not in the window, so closing and reopening the window keeps the place.
    @State private var navigator: AppNavigator
    /// The Tracker (`actions.tracker`) and what the user is doing with its Tasks.
    @State private var actions: TaskActionsModel
    @State private var captureSettings = AppDependencies.makeCaptureSettings()
    @State private var agentAccess: AgentAccessModel
    @State private var notificationSettings: NotificationSettingsModel
    /// The Spotlight-style Capture window, opened by the global hotkey and the menu bar icon.
    @State private var captureWindow: CaptureWindowController
    /// The dialog for a new Task over other apps, opened by the global hotkey and the menu bar icon.
    @State private var newTaskWindow: NewTaskWindowController
    @State private var hotkeys: HotkeysModel

    init() {
        let commands = AppDependencies.makeCommandLayer()
        self.commands = commands
        let navigator = AppNavigator(selectedArea: .calendar)
        _navigator = State(initialValue: navigator)
        let actions = TaskActionsModel(
            tracker: TrackerModel(commands: commands, navigator: navigator),
            unfinishedTask: AppAdapters.current.unfinishedTask)
        _actions = State(initialValue: actions)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let agentAccess = AgentAccessModel(commands: commands, version: version)
        _agentAccess = State(initialValue: agentAccess)
        // The MCP server runs while the app runs, if the user left Agent access on.
        if AppAdapters.isLive { _Concurrency.Task { await agentAccess.restore() } }
        let notifier = AppDependencies.makePlannedDateNotifier(commands: commands)
        _notificationSettings = State(initialValue: NotificationSettingsModel(notifier: notifier))
        _Concurrency.Task { await notifier.run() }
        let captureWindow = CaptureWindowController(
            model: CaptureWindowModel(capture: AppDependencies.makeCaptureModel(commands: commands)))
        _captureWindow = State(initialValue: captureWindow)
        let newTaskWindow = NewTaskWindowController(model: NewTaskWindowModel(actions: actions))
        _newTaskWindow = State(initialValue: newTaskWindow)
        let hotkeys = HotkeysModel(system: AppAdapters.makeHotkeys())
        hotkeys.start { hotkey in
            switch hotkey {
            case .capture: captureWindow.hotkeyPressed()
            case .newTask: newTaskWindow.open()
            }
        }
        _hotkeys = State(initialValue: hotkeys)
        AppDependencies.startCaptureQueue(commands: commands)
    }

    var body: some Scene {
        WindowGroup(id: MacScene.main) {
            MacShell(commands: commands, navigator: navigator, actions: actions) { captureWindow.open() }
                #if DEBUG
                .task { await Demo.current?.show(navigator, actions.tracker) }
                #endif
                .opensTaskLinks(commands: commands)
                .environment(navigator)
                .environment(hotkeys)
                .onChange(of: scenePhase) {
                    if scenePhase == .active {
                        _Concurrency.Task { await AppDependencies.syncNow() }
                        _Concurrency.Task { await AppDependencies.processCaptureQueue(commands: commands) }
                    }
                }
        }
        .commands { OrganaiserCommands(actions: actions) }
        Settings {
            TabView {
                HotkeySettingsView(hotkeys: hotkeys)
                    .tabItem { Label("Hotkeys", systemImage: "keyboard") }
                CaptureSettingsView(settings: captureSettings)
                    .tabItem { Label("Capture", systemImage: "mic") }
                AgentAccessSettingsView(access: agentAccess)
                    .tabItem { Label("Agent access", systemImage: "point.3.connected.trianglepath.dotted") }
                NotificationSettingsView(settings: notificationSettings)
                    .tabItem { Label("Notifications", systemImage: "bell") }
            }
            .frame(minWidth: 520, minHeight: 440)
        }
        MenuBarExtra {
            MenuBarIconMenu(captureWindow: captureWindow, newTaskWindow: newTaskWindow, hotkeys: hotkeys)
        } label: {
            Image(systemName: captureWindow.model.capture.isRecording ? "waveform.circle.fill" : "waveform")
                .accessibilityLabel("Organaiser")
        }
    }
}

enum MacScene {
    /// The main window (sidebar and Areas).
    static let main = "main"
}

/// The menu bar icon's menu: start a Capture or write a Task from any app, or bring Organaiser forward.
private struct MenuBarIconMenu: View {
    let captureWindow: CaptureWindowController
    let newTaskWindow: NewTaskWindowController
    let hotkeys: HotkeysModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(captureWindow.model.capture.isRecording ? "Stop Capture" : "New Capture") {
            captureWindow.hotkeyPressed()
        }
        .keyboardShortcut(hotkeys.keys(for: .capture)?.shortcut.toSwiftUI)
        Button("New Task…") { newTaskWindow.open() }
            .keyboardShortcut(hotkeys.keys(for: .newTask)?.shortcut.toSwiftUI)
        Button("Open Organaiser") {
            // The main window may have been closed; the Capture panel is not a main window.
            if !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) {
                openWindow(id: MacScene.main)
            }
            NSApp.activate()
        }
        SettingsLink { Text("Settings…") }
        Divider()
        Button("Quit Organaiser") { NSApp.terminate(nil) }
    }
}

/// Registers for the pushes CloudKit sends when another device changed Tracker data.
final class MacAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if AppDependencies.syncsWithICloud, AppAdapters.isLive { NSApplication.shared.registerForRemoteNotifications() }
    }
}

/// The menu bar commands. Every shortcut comes from `AppAction`, the app's one list of shortcuts.
struct OrganaiserCommands: Commands {
    let actions: TaskActionsModel
    @FocusedValue(\.appNavigator) private var navigator
    @FocusedValue(\.calendarNavigation) private var calendar

    var body: some Commands {
        // File: create items (replaces New Window: the app works in one window).
        CommandGroup(replacing: .newItem) {
            Button(AppAction.newTask.title) { actions.startNewTask() }
                .keyboardShortcut(.newTask)
                .disabled(navigator == nil)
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
            Button(AppAction.switchLayout.title) { actions.tracker.switchLayout() }
                .keyboardShortcut(.switchLayout)
                .disabled(navigator?.selectedArea != .tracker)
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
