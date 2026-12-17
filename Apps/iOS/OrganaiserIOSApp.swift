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

    var body: some View {
        TabView {
            ForEach(Area.allCases) { area in
                NavigationStack {
                    AreaView(area: area, commands: commands)
                }
                .tabItem { Label(area.title, systemImage: area.systemImage) }
            }
        }
    }
}
