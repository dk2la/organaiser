import OrganaiserCore
import OrganaiserDesign
import SwiftUI

enum MacScene {
    /// The main window (sidebar and Areas).
    static let main = "main"
}

/// The Mac window: the sidebar with the Areas and the views of the Tracker, and the selected one on the right.
/// Its `AppNavigator` lets the menu commands switch Areas and create items.
struct MacShell: View {
    let commands: CommandLayer
    let navigator: AppNavigator
    let actions: TaskActionsModel
    /// Opens the Capture window and starts recording.
    let startCapture: () -> Void

    private var tracker: TrackerModel { actions.tracker }

    var body: some View {
        NavigationSplitView {
            MacSidebar(navigator: navigator, tracker: tracker, startCapture: startCapture)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
        } detail: {
            if let area = navigator.selectedArea {
                // A stack per Area: a Task or a Project opens over it, and going back finds it as it was.
                NavigationStack(path: Binding {
                    navigator.path(over: area)
                } set: {
                    navigator.setPath($0, over: area)
                }) {
                    AreaView(area: area, commands: commands)
                        .navigationDestination(for: AppRoute.self) { screen(for: $0) }
                }
                .id(area)
            }
        }
        .environment(navigator)
        .environment(tracker)
        .environment(actions)
        .focusedSceneValue(\.appNavigator, navigator)
        .keepsUpToDate(tracker)
        .showsCommandPalette(actions.palette)
        .sheet(isPresented: Bindable(actions).isShowingShortcuts) { ShortcutSheet() }
        .newTaskDialog(Bindable(actions).newTask)
        .editsSavedView(Bindable(actions).savedViewEditor)
        .sendsKeys(to: actions)
    }

    @ViewBuilder
    private func screen(for route: AppRoute) -> some View {
        switch route {
        case .projects: ProjectListView(commands: commands)
        case .drafts: DraftListView(commands: commands) { actions.open($0) }
        case .projectSettings(let id):
            ProjectSettingsView(commands: commands, projectID: id, close: { navigator.goBack() }).id(id)
        case .epics(let id):
            EpicsView(commands: commands, projectID: id, open: { navigator.open(.epic($0)) }).id(id)
        case .epic(let id):
            EpicPageView(commands: commands, epicID: id, actions: epicActions(id)).id(id)
                .showsTrackerMessages(of: actions)
        case .note(let id): NoteView(commands: commands, noteID: id)
        case .task(let id):
            TaskPageView(
                commands: commands, taskID: id, presentation: .page(back: { navigator.goBack() }),
                commentDrafts: actions.commentDrafts, openNote: { navigator.open(note: $0) }
            )
            .id(id)
            .showsTrackerMessages(of: actions)
            // The page has its own way back, next to the Project and the Task key.
            .navigationBarBackButtonHidden()
        }
    }

    private func epicActions(_ id: Epic.ID) -> EpicPageView.Actions {
        EpicPageView.Actions(
            openTask: { navigator.open(task: $0) },
            newTask: { actions.startNewTask(with: $0) },
            showTasks: {
                tracker.open(.epic(id, project: $0))
                navigator.showStart(of: .tracker)
            },
            openEpics: { navigator.open(.epics($0)) },
            close: { navigator.goBack() })
    }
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
