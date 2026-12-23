import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Mac window: the sidebar with the Areas and the views of the Tracker, and the selected one on the right.
/// Its `AppNavigator` lets the menu commands switch Areas and create items.
struct MacShell: View {
    let commands: CommandLayer
    @Bindable var navigator: AppNavigator
    let tracker: TrackerModel
    /// Opens the Capture window and starts recording.
    let startCapture: () -> Void
    @State private var path = NavigationPath()

    var body: some View {
        NavigationSplitView {
            MacSidebar(navigator: navigator, tracker: tracker, path: $path, startCapture: startCapture)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
        } detail: {
            if let selection = navigator.selectedArea {
                // A stack per Area, so screens such as Projects can open further screens.
                NavigationStack(path: $path) {
                    AreaView(area: selection, commands: commands)
                        .navigationDestination(for: ProjectRoute.self) { route in
                            switch route {
                            case .all: ProjectListView(commands: commands)
                            case .project(let key): ProjectView(commands: commands, projectKey: key)
                            }
                        }
                }
                .id(selection)
            }
        }
        .environment(navigator)
        .environment(tracker)
        .focusedSceneValue(\.appNavigator, navigator)
        .onChange(of: navigator.selectedArea) { path = NavigationPath() }
        .onChange(of: navigator.request) {
            // A new item or Go to Task Key starts from the Area's own screen.
            if navigator.request != nil { path = NavigationPath() }
        }
        .keepsUpToDate(tracker)
    }
}

/// The screens to create and edit Projects, opened over the Tracker.
enum ProjectRoute: Hashable {
    case all
    case project(key: String)
}

private extension View {
    /// Loads the open view when it, the Tracker data or the day changes. Also while another Area is shown, for the
    /// Projects and the count of Today in the sidebar.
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
