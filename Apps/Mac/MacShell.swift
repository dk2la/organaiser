import OrganaiserCore
import OrganaiserDesign
import SwiftUI

enum MacScene {
    /// The main window (sidebar and Areas).
    static let main = "main"
}

/// The Mac window as in the redesign prototype: the sidebar, and the selected Area on the right.
/// Its `AppNavigator` lets the menu commands switch Areas and create items.
struct MacShell: View {
    let commands: CommandLayer
    let navigator: AppNavigator
    let actions: TaskActionsModel
    /// Opens the Capture window and starts recording.
    let startCapture: () -> Void

    private var tracker: TrackerModel { actions.tracker }

    var body: some View {
        HStack(spacing: 0) {
            MacSidebar(navigator: navigator, tracker: tracker, quickEntry: startCapture)
            if let area = navigator.selectedArea {
                screens(over: area).id(area)
            }
        }
        .frame(minWidth: 820, minHeight: 520)
        .background(ColorRole.background.color)
        .ignoresSafeArea(.container, edges: .top)
        .font(TextRole.body.font)
        .tint(ColorRole.accent.color)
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

    /// The Area's own screen and those opened over it. The ones below stay as they are and come back when the one on
    /// top is left; meanwhile they take no clicks and no keys.
    private func screens(over area: Area) -> some View {
        let path = navigator.path(over: area)
        return ZStack {
            AreaView(area: area, commands: commands)
                .environment(\.barActions, barActions(in: area, isOver: false))
                .isBelow(!path.isEmpty)
            ForEach(path, id: \.self) { route in
                screen(for: route)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ColorRole.background.color)
                    .environment(\.barActions, barActions(in: area, isOver: true))
                    .isBelow(route != path.last)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func barActions(in area: Area, isOver: Bool) -> BarActions {
        BarActions(
            showCommands: { actions.perform(.commandPalette) },
            dictate: startCapture,
            create: {
                switch area {
                case .notes: actions.perform(.newNote)
                case .calendar: actions.perform(.newEvent)
                default: actions.perform(.newTask)
                }
            },
            goBack: isOver ? { navigator.goBack() } : nil)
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
            EpicPageView(
                commands: commands, epicID: id, drafts: actions.commentDrafts, actions: epicActions(id)
            ).id(id)
                .showsTrackerMessages(of: actions)
        case .settings(let page): MacSettingsView(page: page, navigator: navigator)
        case .note(let id): NoteView(commands: commands, noteID: id, close: { navigator.goBack() })
        case .task(let id):
            TaskPageView(
                commands: commands, taskID: id, presentation: .page(back: { navigator.goBack() }),
                commentDrafts: actions.commentDrafts, openNote: { navigator.open(note: $0) }
            )
            .id(id)
            .showsTrackerMessages(of: actions)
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
    /// Covered by another screen: kept, but out of sight and out of reach.
    func isBelow(_ isBelow: Bool) -> some View {
        opacity(isBelow ? 0 : 1)
            .disabled(isBelow)
            .allowsHitTesting(!isBelow)
            .accessibilityHidden(isBelow)
    }
}
