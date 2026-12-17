import KeyboardShortcuts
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
    }

    var body: some Scene {
        WindowGroup(id: MacScene.main) {
            MacShell(commands: commands)
                .opensTaskLinks(commands: commands)
                .onChange(of: scenePhase) {
                    if scenePhase == .active { _Concurrency.Task { await AppDependencies.syncNow() } }
                }
        }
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

/// The Mac window: a sidebar with one item per Area and the selected Area on the right.
struct MacShell: View {
    let commands: CommandLayer
    @State private var selection: Area? = .calendar

    var body: some View {
        NavigationSplitView {
            List(Area.allCases, selection: $selection) { area in
                Label(area.title, systemImage: area.systemImage)
                    .tag(area)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 200)
        } detail: {
            if let selection {
                // A stack per Area, so screens such as Projects can open further screens.
                NavigationStack {
                    AreaView(area: selection, commands: commands)
                }
                .id(selection)
            }
        }
    }
}
