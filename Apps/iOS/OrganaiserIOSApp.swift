import OrganaiserCore
import SwiftUI

@main
struct OrganaiserIOSApp: App {
    private let commands = AppDependencies.makeCommandLayer()

    var body: some Scene {
        WindowGroup {
            IOSShell(commands: commands)
        }
    }
}

/// The iPhone screen: a tab bar with one tab per Area.
struct IOSShell: View {
    let commands: CommandLayer
    @State private var captureSettings = CaptureSettingsModel.live()

    var body: some View {
        TabView {
            ForEach(Area.allCases) { area in
                NavigationStack {
                    AreaView(area: area, commands: commands)
                }
                .tabItem { Label(area.title, systemImage: area.systemImage) }
            }
            NavigationStack {
                CaptureSettingsView(settings: captureSettings)
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
}
