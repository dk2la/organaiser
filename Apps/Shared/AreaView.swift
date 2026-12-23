import OrganaiserCore
import SwiftUI

/// The screen of one Area, used by the Mac sidebar and the iPhone tab bar alike.
struct AreaView: View {
    let area: Area
    let commands: CommandLayer
    #if os(macOS)
    @Environment(TaskActionsModel.self) private var actions: TaskActionsModel?
    #endif

    var body: some View {
        screen.showsSyncProblem()
    }

    @ViewBuilder private var screen: some View {
        switch area {
        case .tracker:
            #if os(macOS)
            if let actions { TrackerView(actions: actions) }
            #else
            TrackerBoardView(commands: commands)
            #endif
        case .calendar:
            CalendarView(commands: commands)
        case .capture:
            CaptureView(commands: commands)
        case .activityLog:
            ActivityLogView(commands: commands)
        case .notes:
            NoteListView(commands: commands)
        case .trash:
            TrashView(commands: commands)
        }
    }
}
