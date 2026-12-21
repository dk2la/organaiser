import KeyboardShortcuts
import OrganaiserCore
import OrganaiserDesign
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
    /// The Spotlight-style Capture window, opened by the global hotkey and the menu bar icon.
    @State private var captureWindow: CaptureWindowController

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
        _captureWindow = State(initialValue: CaptureWindowController(
            model: CaptureWindowModel(capture: AppDependencies.makeCaptureModel(commands: commands))))
        AppDependencies.startCaptureQueue(commands: commands)
    }

    var body: some Scene {
        WindowGroup(id: MacScene.main) {
            MacShell(commands: commands) { captureWindow.open() }
                .opensTaskLinks(commands: commands)
                .onChange(of: scenePhase) {
                    if scenePhase == .active {
                        _Concurrency.Task { await AppDependencies.syncNow() }
                        _Concurrency.Task { await AppDependencies.processCaptureQueue(commands: commands) }
                    }
                }
        }
        .commands { OrganaiserCommands() }
        Settings {
            TabView {
                CaptureSettingsView(settings: captureSettings) {
                    Section {
                        KeyboardShortcuts.Recorder("Capture hotkey", name: .captureWindow)
                    } footer: {
                        Text("Opens the Capture window from any app and starts recording; press it again to stop.")
                    }
                }
                .tabItem { Label("Capture", systemImage: "mic") }
                AgentAccessSettingsView(access: agentAccess)
                    .tabItem { Label("Agent access", systemImage: "point.3.connected.trianglepath.dotted") }
                NotificationSettingsView(settings: notificationSettings)
                    .tabItem { Label("Notifications", systemImage: "bell") }
            }
            .frame(minWidth: 520, minHeight: 440)
        }
        MenuBarExtra {
            CaptureMenu(captureWindow: captureWindow)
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

/// The menu bar icon's menu: start a Capture from any app, or bring Organaiser forward.
private struct CaptureMenu: View {
    let captureWindow: CaptureWindowController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(captureWindow.model.capture.isRecording ? "Stop Capture" : "New Capture") {
            captureWindow.hotkeyPressed()
        }
        .globalKeyboardShortcut(.captureWindow)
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
        if AppDependencies.syncsWithICloud { NSApplication.shared.registerForRemoteNotifications() }
    }
}

/// The Mac window: a sidebar with the red Capture button and one item per Area, and the selected Area
/// on the right. Its `AppNavigator` lets the menu commands switch Areas and create items.
struct MacShell: View {
    let commands: CommandLayer
    /// Opens the Capture window and starts recording.
    let startCapture: () -> Void
    @State private var hotkey = CaptureHotkeyHint()
    @State private var navigator = AppNavigator(selectedArea: .calendar)
    @State private var path = NavigationPath()

    var body: some View {
        NavigationSplitView {
            List(Area.allCases, selection: $navigator.selectedArea) { area in
                Label(area.title, systemImage: area.systemImage)
                    .tag(area)
            }
            .safeAreaInset(edge: .top) {
                CaptureButton(placement: .sidebar(hint: hotkey.text), action: startCapture)
                    .padding(.horizontal, Spacing.medium + Spacing.tiny)
                    .padding(.bottom, Spacing.medium)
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
