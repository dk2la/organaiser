import OrganaiserCore
import SwiftUI

@main
struct OrganaiserIOSApp: App {
    var body: some Scene {
        WindowGroup {
            IOSShell()
        }
    }
}

/// The iPhone screen: a tab bar with one tab per Area.
struct IOSShell: View {
    var body: some View {
        TabView {
            ForEach(Area.allCases) { area in
                NavigationStack {
                    AreaPlaceholder(area: area)
                }
                .tabItem { Label(area.title, systemImage: area.systemImage) }
            }
        }
    }
}
