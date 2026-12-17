import OrganaiserCore
import SwiftUI

@main
struct OrganaiserIOSApp: App {
    @UIApplicationDelegateAdaptor private var appDelegate: IOSAppDelegate
    @Environment(\.scenePhase) private var scenePhase
    private let commands: CommandLayer
    @State private var notificationSettings: NotificationSettingsModel

    init() {
        let commands = AppDependencies.makeCommandLayer()
        self.commands = commands
        let notifier = AppDependencies.makePlannedDateNotifier(commands: commands)
        _notificationSettings = State(initialValue: NotificationSettingsModel(notifier: notifier))
        _Concurrency.Task { await notifier.run() }
        AppDependencies.startCaptureQueue(commands: commands)
    }

    var body: some Scene {
        WindowGroup {
            IOSShell(commands: commands, notificationSettings: notificationSettings)
                .opensTaskLinks(commands: commands)
                .onChange(of: scenePhase) {
                    if scenePhase == .active {
                        _Concurrency.Task { await AppDependencies.syncNow() }
                        _Concurrency.Task { await AppDependencies.processCaptureQueue(commands: commands) }
                    }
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
    let notificationSettings: NotificationSettingsModel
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
                List {
                    NavigationLink("Capture") {
                        CaptureSettingsView(settings: captureSettings).navigationTitle("Capture")
                    }
                    NavigationLink("Notifications") {
                        NotificationSettingsView(settings: notificationSettings).navigationTitle("Notifications")
                    }
                }
                .navigationTitle("Settings")
            }
            .tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
}
