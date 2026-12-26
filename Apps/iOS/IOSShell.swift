import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The iPhone screen: a tab bar with the Areas of `Area.iPhoneTabs` and More (the other Areas and the settings), and
/// one button over it that writes when it is tapped and dictates while it is held.
struct IOSShell: View {
    let commands: CommandLayer
    let notificationSettings: NotificationSettingsModel
    let actions: TaskActionsModel
    @State private var entryButton: EntryButtonModel
    @Environment(\.scenePhase) private var scenePhase
    private let dictationLauncher = Launcher.capture
    private let newTaskLauncher = Launcher.newTask

    init(commands: CommandLayer, notificationSettings: NotificationSettingsModel, actions: TaskActionsModel) {
        self.commands = commands
        self.notificationSettings = notificationSettings
        self.actions = actions
        _entryButton = State(initialValue: EntryButtonModel(actions: actions))
    }

    private var tracker: TrackerModel { actions.tracker }
    private var navigator: AppNavigator { tracker.navigator }

    /// The tab of the Area the navigator is in, so that a dictation can go to its Note.
    private var selectedTab: Binding<IOSTab> {
        Binding { IOSTab(showing: navigator.selectedArea) } set: { navigator.selectedArea = $0.area }
    }

    var body: some View {
        TabView(selection: selectedTab) {
            ForEach(Area.iPhoneTabs) { area in
                screen(of: area)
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
            EntryButton(model: entryButton)
                .inPlaceOfEntryButton()
                .ignoresSafeArea(.keyboard)
                .hiddenOverKeyboard()
        }
        .showsToasts(of: actions, bottom: EntryButton.clearance)
        .onChange(of: mayDictate, initial: true) { startRequestedDictation() }
        // A new Task asked for from Siri, the Action Button, a widget or Control Center: the dialog opens over
        // whatever is on the screen.
        .onChange(of: newTaskLauncher.hasPendingStart, initial: true) {
            actions.startNewTask(ifRequestedBy: newTaskLauncher)
        }
        .newTaskDialog(Bindable(actions).newTask)
        .showsQuickEntry(actions.quickEntry)
        .savesDictationInBackground(actions.quickEntry)
        .keepsUpToDate(tracker)
        .environment(navigator)
        .environment(actions)
        #if DEBUG
        .task { await Demo.current?.show(actions) }
        .task { await Demo.current?.use(entryButton, of: actions) }
        #endif
    }

    /// Changes when a dictation asked for from Siri, the Action Button, a widget or Control Center may start.
    private var mayDictate: [Bool] {
        [dictationLauncher.hasPendingStart, scenePhase == .active, actions.newTask == nil]
    }

    private func startRequestedDictation() {
        // iOS lets an app start the microphone only in the foreground.
        if scenePhase == .active { actions.startDictation(ifRequestedBy: dictationLauncher) }
    }

    @ViewBuilder
    private func screen(of area: Area) -> some View {
        if area == .tracker {
            // It has a navigation stack of its own, which opens on Today.
            PhoneTracker(actions: actions)
        } else {
            NavigationStack {
                AreaView(area: area, commands: commands)
            }
        }
    }
}

private extension View {
    /// The iPhone does not let the app listen in the background, nor after it locked itself: what was said until the
    /// user leaves is saved, and the screen stays on while they speak.
    func savesDictationInBackground(_ entry: QuickEntryModel) -> some View {
        modifier(BackgroundDictationSaver(entry: entry))
    }
}

private struct BackgroundDictationSaver: ViewModifier {
    let entry: QuickEntryModel
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onChange(of: entry.isListening) { _, isListening in
                UIApplication.shared.isIdleTimerDisabled = isListening
            }
            .onChange(of: scenePhase) { if scenePhase == .background { save() } }
    }

    /// The last words take a moment, in which iOS must not suspend the app.
    private func save() {
        let time = BackgroundTime(for: "Save the dictation")
        _Concurrency.Task {
            await entry.leaveApp()
            time.end()
        }
    }
}

/// Some seconds of work after the user left the app. iOS ends an app that does not give them back.
@MainActor
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(for name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { self.end() }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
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
            .listRowBackground(ColorRole.sheet.color)
            Section("Settings") {
                NavigationLink {
                    CaptureSettingsView(settings: captureSettings).navigationTitle(SettingsPage.voice.title)
                } label: {
                    Label(SettingsPage.voice.title, systemImage: SettingsPage.voice.systemImage)
                }
                NavigationLink {
                    NotificationSettingsView(settings: notificationSettings).navigationTitle("Notifications")
                } label: {
                    Label("Notifications", systemImage: "bell")
                }
            }
            .listRowBackground(ColorRole.sheet.color)
        }
        .screenBackground()
        .navigationTitle("More")
    }
}

/// A tab of the iPhone tab bar.
enum IOSTab: Hashable {
    case area(Area)
    case more

    /// The tab that shows `area`, or leads to it.
    init(showing area: Area?) {
        self = area.flatMap { Area.iPhoneTabs.contains($0) ? .area($0) : nil } ?? .more
    }

    /// nil for More.
    var area: Area? { if case .area(let area) = self { area } else { nil } }

    /// The tab a fresh start opens.
    static var start: IOSTab {
        #if DEBUG
        if let area = Demo.current?.area { return IOSTab(showing: area) }
        #endif
        return .area(Area.iPhoneTabs[0])
    }
}
