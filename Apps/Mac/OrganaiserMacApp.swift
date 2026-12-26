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
    /// The dialog for a new Task over other apps, opened by the global hotkey and the menu bar icon.
    @State private var newTaskWindow: NewTaskWindowController
    /// The panel for dictating over other apps, opened the same way.
    @State private var dictationWindows: DictationWindows
    @State private var hotkeys: HotkeysModel
    @State private var mainWindow: MainWindow

    init() {
        let commands = AppDependencies.makeCommandLayer()
        self.commands = commands
        let navigator = AppNavigator(selectedArea: .notes)
        _navigator = State(initialValue: navigator)
        let actions = TaskActionsModel(
            tracker: TrackerModel(
                commands: commands, navigator: navigator, unsavedViews: AppAdapters.current.unsavedViews),
            unfinishedTask: AppAdapters.current.unfinishedTask,
            commentDrafts: AppAdapters.current.commentDrafts,
            quickEntry: AppDependencies.makeQuickEntryTools())
        actions.copy = { Clipboard.copy($0) }
        _actions = State(initialValue: actions)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let agentAccess = AgentAccessModel(commands: commands, version: version)
        _agentAccess = State(initialValue: agentAccess)
        // The MCP server runs while the app runs, if the user left Agent access on.
        if AppAdapters.isLive { _Concurrency.Task { await agentAccess.restore() } }
        let notifier = AppDependencies.makePlannedDateNotifier(commands: commands)
        _notificationSettings = State(initialValue: NotificationSettingsModel(notifier: notifier))
        _Concurrency.Task { await notifier.run() }
        let mainWindow = MainWindow()
        _mainWindow = State(initialValue: mainWindow)
        let newTaskWindow = NewTaskWindowController(model: NewTaskWindowModel(actions: actions))
        _newTaskWindow = State(initialValue: newTaskWindow)
        let hotkeys = HotkeysModel(system: AppAdapters.makeHotkeys())
        let dictationWindows = DictationWindows(
            actions: actions, navigator: navigator, hotkeys: hotkeys, mainWindow: mainWindow)
        _dictationWindows = State(initialValue: dictationWindows)
        hotkeys.start { hotkey in
            switch hotkey {
            case .capture: dictationWindows.toggle()
            case .newTask: newTaskWindow.open()
            }
        }
        _hotkeys = State(initialValue: hotkeys)
        AppDependencies.startCaptureQueue(commands: commands)
        AppDependencies.startReadingGitHub(commands: commands)
        AppDependencies.startSprintRollover(commands: commands)
    }

    var body: some Scene {
        WindowGroup(id: MacScene.main) {
            MacShell(commands: commands, navigator: navigator, actions: actions)
                #if DEBUG
                .task { await Demo.current?.show(navigator, actions.tracker, dictationWindows) }
                #endif
                .opensTaskLinks(commands: commands)
                .environment(navigator)
                .environment(\.macSettings, MacSettings(
                    hotkeys: hotkeys, voice: captureSettings, agentAccess: agentAccess,
                    notifications: notificationSettings))
                .onChange(of: scenePhase) {
                    if scenePhase == .active {
                        _Concurrency.Task {
                            await AppDependencies.syncNow()
                            try? await commands.rollOverSprints()
                        }
                        _Concurrency.Task { await AppDependencies.processCaptureQueue(commands: commands) }
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1200, height: 800)
        .commands {
            OrganaiserCommands(actions: actions)
            TaskCommands(actions: actions)
        }
        MenuBarExtra {
            MenuBarIconMenu(
                actions: actions, newTaskWindow: newTaskWindow, dictationWindows: dictationWindows, hotkeys: hotkeys,
                navigator: navigator, mainWindow: mainWindow)
        } label: {
            MenuBarIcon(actions: actions, mainWindow: mainWindow)
        }
    }
}

private struct MenuBarIcon: View {
    let actions: TaskActionsModel
    let mainWindow: MainWindow
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: actions.isDictating ? "waveform.circle.fill" : "waveform")
            .accessibilityLabel(actions.isDictating ? "Organaiser, listening" : "Organaiser")
            .onAppear { mainWindow.openAgain = { openWindow(id: MacScene.main) } }
    }
}

/// The menu bar icon's menu: dictate a Note or write a Task from any app, or bring Organaiser forward.
private struct MenuBarIconMenu: View {
    let actions: TaskActionsModel
    let newTaskWindow: NewTaskWindowController
    let dictationWindows: DictationWindows
    let hotkeys: HotkeysModel
    let navigator: AppNavigator
    let mainWindow: MainWindow

    var body: some View {
        Button(
            actions.isDictating ? "Save Dictation" : GlobalHotkey.capture.title, action: dictationWindows.toggle
        )
        .keyboardShortcut(hotkeys.keys(for: .capture)?.shortcut.toSwiftUI)
        Button("New Task…") { newTaskWindow.open() }
            .keyboardShortcut(hotkeys.keys(for: .newTask)?.shortcut.toSwiftUI)
        Button("Open Organaiser", action: mainWindow.show)
        Button(AppAction.showSettings.title) {
            navigator.open(settings: navigator.settingsPage ?? .hotkeys)
            mainWindow.show()
        }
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
            item(.newTask)
            item(.newNote)
            item(.newEvent)
            item(.newProject)
            Divider()
            item(.quickEntry)
            item(.dictate)
        }
        CommandGroup(replacing: .appSettings) { item(.showSettings) }
        // View: switch Areas, in sidebar order.
        CommandGroup(before: .sidebar) {
            ForEach(Area.allCases) { area in
                item(.showArea(area))
            }
            Divider()
            item(.switchLayout)
                .disabled(navigator == nil || !actions.isInOverview)
            ForEach([AppAction.addFilter, .displayOptions], id: \.self) { action in
                Button(action.title) { actions.perform(action) }
                    .disabled(navigator == nil || !actions.isInOverview)
            }
            Divider()
        }
        CommandMenu("Go") {
            Button(AppAction.commandPalette.title) {
                // Under a sheet the palette would be out of reach.
                if NSApp.keyWindow?.sheetParent == nil { actions.perform(.commandPalette) }
            }
            .keyboardShortcut(.commandPalette)
            .disabled(navigator == nil)
            Divider()
            Button(AppAction.showToday.title) { calendar?.showToday() }
                .keyboardShortcut(.showToday)
                .disabled(calendar == nil)
            Button("\(AppAction.showPrevious.title) \(calendar?.unit ?? "Week")") { calendar?.showPrevious() }
                .keyboardShortcut(.showPrevious)
                .disabled(calendar == nil)
            Button("\(AppAction.showNext.title) \(calendar?.unit ?? "Week")") { calendar?.showNext() }
                .keyboardShortcut(.showNext)
                .disabled(calendar == nil)
        }
        CommandGroup(replacing: .help) {
            item(.showShortcuts).badge(AppAction.showShortcuts.readableKeys.first.map { Text($0) })
        }
    }

    private func item(_ action: AppAction) -> some View {
        Button(action.title) { actions.perform(action) }
            .keyboardShortcut(action)
            .disabled(navigator == nil)
    }
}
