import OrganaiserCore
import OrganaiserMCP
import SwiftUI

@main
struct OrganaiserMacApp: App {
    private let commands: CommandLayer
    @State private var captureSettings = CaptureSettingsModel.live()
    @State private var agentAccess: AgentAccessModel

    init() {
        let commands = AppDependencies.makeCommandLayer()
        self.commands = commands
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let agentAccess = AgentAccessModel(commands: commands, version: version)
        _agentAccess = State(initialValue: agentAccess)
        // The MCP server runs while the app runs, if the user left Agent access on.
        _Concurrency.Task { await agentAccess.restore() }
    }

    var body: some Scene {
        WindowGroup {
            MacShell(commands: commands)
        }
        Settings {
            TabView {
                CaptureSettingsView(settings: captureSettings)
                    .tabItem { Label("Capture", systemImage: "mic") }
                AgentAccessSettingsView(access: agentAccess)
                    .tabItem { Label("Agent access", systemImage: "point.3.connected.trianglepath.dotted") }
            }
            .frame(minWidth: 520, minHeight: 440)
        }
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
                AreaView(area: selection, commands: commands)
            }
        }
    }
}
