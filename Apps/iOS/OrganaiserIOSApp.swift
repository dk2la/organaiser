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
                // The Capture widget opens organaiser://capture.
                .onOpenURL { url in CaptureLauncher.shared.open(url) }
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

/// The iPhone screen: a tab bar with Calendar, Tracker, Notes, Capture and More (Activity log, Trash and
/// the settings), plus a prominent Capture button that starts a Capture from any other tab.
struct IOSShell: View {
    let commands: CommandLayer
    let notificationSettings: NotificationSettingsModel
    @State private var selectedTab = IOSTab.area(Area.iPhoneTabs[0])
    private let captureLauncher = CaptureLauncher.shared

    var body: some View {
        TabView(selection: $selectedTab) {
            ForEach(Area.iPhoneTabs) { area in
                NavigationStack {
                    AreaView(area: area, commands: commands)
                }
                .tabItem { Label(area.title, systemImage: area.systemImage) }
                .tag(IOSTab.area(area))
            }
            NavigationStack {
                MoreView(commands: commands, notificationSettings: notificationSettings)
            }
            .tabItem { Label("More", systemImage: "ellipsis.circle") }
            .tag(IOSTab.more)
        }
        .overlay(alignment: .bottomTrailing) {
            if selectedTab != .area(.capture) {
                CaptureButton { captureLauncher.requestStart() }
                    .padding(.trailing, 20)
                    .padding(.bottom, 64)
            }
        }
        // A Capture started from the Capture button, Siri, the Action Button, a widget or Control Center:
        // show the Capture tab, whose screen starts recording.
        .onChange(of: captureLauncher.hasPendingStart, initial: true) {
            if captureLauncher.hasPendingStart { selectedTab = .area(.capture) }
        }
    }
}

/// The round button that starts a Capture, always one tap away.
private struct CaptureButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "mic.fill")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 60, height: 60)
                .background(Circle().fill(Color.accentColor))
                .shadow(radius: 4, y: 2)
        }
        .accessibilityLabel("New Capture")
    }
}

/// The "More" tab: the Areas without their own tab, and the settings.
private struct MoreView: View {
    let commands: CommandLayer
    let notificationSettings: NotificationSettingsModel
    @State private var captureSettings = CaptureSettingsModel.live()

    var body: some View {
        List {
            Section {
                ForEach(Area.iPhoneMore) { area in
                    NavigationLink {
                        AreaView(area: area, commands: commands)
                    } label: {
                        Label(area.title, systemImage: area.systemImage)
                    }
                }
            }
            Section("Settings") {
                NavigationLink {
                    CaptureSettingsView(settings: captureSettings).navigationTitle("Capture")
                } label: {
                    Label("Capture", systemImage: "waveform")
                }
                NavigationLink {
                    NotificationSettingsView(settings: notificationSettings).navigationTitle("Notifications")
                } label: {
                    Label("Notifications", systemImage: "bell")
                }
            }
        }
        .navigationTitle("More")
    }
}

/// A tab of the iPhone tab bar.
enum IOSTab: Hashable {
    case area(Area)
    case more
}
