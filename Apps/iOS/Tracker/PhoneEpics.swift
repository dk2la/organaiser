import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The epics of a Project on the iPhone.
struct PhoneEpics: View {
    let actions: TaskActionsModel
    let projectID: Project.ID

    var body: some View {
        EpicsView(commands: actions.tracker.commands, projectID: projectID) {
            actions.tracker.navigator.open(.epic($0))
        }
        .contentMargins(.bottom, CaptureButtonStyle.floatingContentClearance, for: .scrollContent)
    }
}

/// The page of an epic on the iPhone.
struct PhoneEpicPage: View {
    let actions: TaskActionsModel
    let epicID: Epic.ID

    private var tracker: TrackerModel { actions.tracker }

    var body: some View {
        EpicPageView(
            commands: tracker.commands, epicID: epicID, drafts: actions.commentDrafts,
            actions: EpicPageView.Actions(
                openTask: { tracker.navigator.open(task: $0) },
                newTask: { actions.startNewTask(with: $0) },
                showTasks: {
                    tracker.open(.epic(epicID, project: $0))
                    tracker.showsViewList = false
                },
                openEpics: { tracker.navigator.open(.epics($0)) },
                close: { tracker.navigator.goBack() })
        )
        .contentMargins(.bottom, CaptureButtonStyle.floatingContentClearance, for: .scrollContent)
        .scrollDismissesKeyboard(.interactively)
    }
}

/// From the view of a Project to its epics, and from the Tasks of an epic to its page. For the menu of a view.
struct PhoneEpicLinks: View {
    let tracker: TrackerModel

    var body: some View {
        switch tracker.view {
        case .project(let id):
            Button("Epics", systemImage: "square.stack.3d.up") { tracker.navigator.open(.epics(id)) }
        case .epic(let id, _):
            Button("Epic Page", systemImage: "square.stack.3d.up") { tracker.navigator.open(.epic(id)) }
        default: EmptyView()
        }
    }
}
