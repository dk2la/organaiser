import OrganaiserCore
import OrganaiserDesign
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
        AppDependencies.startSprintRollover(commands: commands)
    }

    var body: some Scene {
        WindowGroup {
            IOSShell(commands: commands, notificationSettings: notificationSettings)
                .opensTaskLinks(commands: commands)
                // The Capture widget opens organaiser://capture.
                .onOpenURL { url in CaptureLauncher.shared.open(url) }
                .onChange(of: scenePhase) {
                    if scenePhase == .active {
                        _Concurrency.Task {
                            await AppDependencies.syncNow()
                            try? await commands.rollOverSprints()
                        }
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
        if AppDependencies.syncsWithICloud, AppAdapters.isLive { application.registerForRemoteNotifications() }
        return true
    }
}

/// The iPhone screen: a tab bar with Calendar, Tracker, Notes, Capture and More (Activity log, Trash and
/// the settings), plus a prominent Capture button that starts a Capture from any other tab.
struct IOSShell: View {
    let commands: CommandLayer
    let notificationSettings: NotificationSettingsModel
    @State private var selectedTab = IOSTab.start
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
                // 16 pt from the edge and above the tab bar, as in the prototype's `.pcap`.
                CaptureButton(placement: .floating) { captureLauncher.requestStart() }
                    .padding(.trailing, CaptureButtonStyle.floatingEdgeInset)
                    .padding(.bottom, CaptureButtonStyle.floatingBottomPadding)
            }
        }
        // A Capture started from the Capture button, Siri, the Action Button, a widget or Control Center:
        // show the Capture tab, whose screen starts recording.
        .onChange(of: captureLauncher.hasPendingStart, initial: true) {
            if captureLauncher.hasPendingStart { selectedTab = .area(.capture) }
        }
    }
}

/// The "More" tab: the Areas without their own tab, and the settings.
private struct MoreView: View {
    let commands: CommandLayer
    let notificationSettings: NotificationSettingsModel
    @State private var captureSettings = AppDependencies.makeCaptureSettings()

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

    /// The tab a fresh start opens.
    static var start: IOSTab {
        #if DEBUG
        if let area = Demo.current?.area { return Area.iPhoneTabs.contains(area) ? .area(area) : .more }
        #endif
        return .area(Area.iPhoneTabs[0])
    }
}
