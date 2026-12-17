import OrganaiserCore
import SwiftUI

@main
struct OrganaiserMacApp: App {
    private let commands = AppDependencies.makeCommandLayer()
    @State private var captureSettings = CaptureSettingsModel.live()

    var body: some Scene {
        WindowGroup {
            MacShell(commands: commands)
        }
        Settings {
            CaptureSettingsView(settings: captureSettings)
                .frame(minWidth: 480, minHeight: 420)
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
