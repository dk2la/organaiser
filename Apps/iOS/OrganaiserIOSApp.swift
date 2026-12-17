import OrganaiserCore
import SwiftUI

@main
struct OrganaiserIOSApp: App {
    @UIApplicationDelegateAdaptor private var appDelegate: IOSAppDelegate
    @Environment(\.scenePhase) private var scenePhase
    private let commands = AppDependencies.makeCommandLayer()

    var body: some Scene {
        WindowGroup {
            IOSShell(commands: commands)
                .opensTaskLinks(commands: commands)
                .onChange(of: scenePhase) {
                    if scenePhase == .active { _Concurrency.Task { await AppDependencies.syncNow() } }
                }
        }
    }
}

/// Registers for the pushes CloudKit sends when another device changed Tracker data.
final class IOSAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        if AppDependencies.syncsWithICloud { application.registerForRemoteNotifications() }
        return true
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
