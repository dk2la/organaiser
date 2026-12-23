import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The iPhone screen: a tab bar with Calendar, Tracker, Notes, Capture and More (Activity log, Trash and
/// the settings), plus a prominent Capture button that starts a Capture from any other tab. In the Tracker the
/// button for a new Task is beside it.
struct IOSShell: View {
    let commands: CommandLayer
    let notificationSettings: NotificationSettingsModel
    let actions: TaskActionsModel
    @State private var selectedTab = IOSTab.start
    private let captureLauncher = CaptureLauncher.shared
    private let newTaskLauncher = NewTaskLauncher.shared

    private var tracker: TrackerModel { actions.tracker }

    var body: some View {
        TabView(selection: $selectedTab) {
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
        .overlay(alignment: .bottomTrailing) { floatingButtons.ignoresSafeArea(.keyboard) }
        // A Capture started from the Capture button, Siri, the Action Button, a widget or Control Center:
        // show the Capture tab, whose screen starts recording.
        .onChange(of: captureLauncher.hasPendingStart, initial: true) {
            guard captureLauncher.hasPendingStart else { return }
            actions.newTask?.leave()  // It would cover the recording. Its text stays.
            selectedTab = .area(.capture)
        }
        // A new Task asked for from Siri, the Action Button, a widget or Control Center: the dialog opens over
        // whatever is on the screen.
        .onChange(of: newTaskLauncher.hasPendingStart, initial: true) {
            actions.startNewTask(ifRequestedBy: newTaskLauncher)
        }
        .newTaskDialog(Bindable(actions).newTask)
        .keepsUpToDate(tracker)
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

    @ViewBuilder private var floatingButtons: some View {
        if selectedTab != .area(.capture) {
            // 16 pt from the edge and above the tab bar, as in the prototype's `.pcap`.
            HStack(spacing: Spacing.large) {
                if selectedTab == .area(.tracker) {
                    NewTaskButton { actions.startNewTask(in: tracker.shownColumnForNewTask) }
                }
                CaptureButton(placement: .floating) { captureLauncher.requestStart() }
            }
            // Like the tab bar, they do not grow with the largest text sizes, which would cover the content.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .padding(.trailing, CaptureButtonStyle.floatingEdgeInset)
            .padding(.bottom, CaptureButtonStyle.floatingBottomPadding)
        }
    }
}

private extension View {
    /// Loads the open view when it, the Tracker data or the day changes.
    func keepsUpToDate(_ tracker: TrackerModel) -> some View {
        task { await tracker.followUpdates() }
            .task(id: tracker.request) { await tracker.refresh() }
            .onReceive(
                NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
                    .merge(with: NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange))
                    .receive(on: DispatchQueue.main)
            ) { _ in _Concurrency.Task { await tracker.refresh() } }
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
