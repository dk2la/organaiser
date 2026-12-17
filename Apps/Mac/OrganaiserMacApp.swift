import OrganaiserCore
import SwiftUI

@main
struct OrganaiserMacApp: App {
    @NSApplicationDelegateAdaptor private var appDelegate: MacAppDelegate
    @Environment(\.scenePhase) private var scenePhase
    private let commands = AppDependencies.makeCommandLayer()
    @State private var captureSettings = CaptureSettingsModel.live()

    var body: some Scene {
        WindowGroup {
            MacShell(commands: commands)
                .onChange(of: scenePhase) {
                    if scenePhase == .active { _Concurrency.Task { await AppDependencies.syncNow() } }
                }
        }
        Settings {
            CaptureSettingsView(settings: captureSettings)
                .frame(minWidth: 480, minHeight: 420)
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
