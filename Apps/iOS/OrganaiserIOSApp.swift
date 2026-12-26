import OrganaiserCore
import OrganaiserDesign
import SwiftUI

@main
struct OrganaiserIOSApp: App {
    @UIApplicationDelegateAdaptor private var appDelegate: IOSAppDelegate
    @Environment(\.scenePhase) private var scenePhase
    private let commands: CommandLayer
    /// Lives as long as the app, so the Tracker keeps its place.
    @State private var actions: TaskActionsModel
    @State private var notificationSettings: NotificationSettingsModel

    init() {
        let commands = AppDependencies.makeCommandLayer()
        self.commands = commands
        let actions = TaskActionsModel(
            tracker: TrackerModel(
                commands: commands, navigator: AppNavigator(selectedArea: IOSTab.start.area),
                unsavedViews: AppAdapters.current.unsavedViews),
            unfinishedTask: AppAdapters.current.unfinishedTask,
            commentDrafts: AppAdapters.current.commentDrafts,
            quickEntry: AppDependencies.makeQuickEntryTools())
        actions.copy = { Clipboard.copy($0) }
        _actions = State(initialValue: actions)
        let notifier = AppDependencies.makePlannedDateNotifier(commands: commands)
        _notificationSettings = State(initialValue: NotificationSettingsModel(notifier: notifier))
        _Concurrency.Task { await notifier.run() }
        AppDependencies.startCaptureQueue(commands: commands)
        AppDependencies.startSprintRollover(commands: commands)
    }

    var body: some Scene {
        WindowGroup {
            IOSShell(commands: commands, notificationSettings: notificationSettings, actions: actions)
                .tint(ColorRole.accent.color)
                .opensTaskLinks(commands: commands)
                // The widgets open organaiser://capture and organaiser://new-task.
                .onOpenURL { url in
                    Launcher.capture.open(url)
                    Launcher.newTask.open(url)
                }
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
