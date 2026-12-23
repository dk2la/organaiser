import OrganaiserCore
import SwiftUI

/// The screen of one Area, used by the Mac sidebar and the iPhone tab bar alike.
struct AreaView: View {
    let area: Area
    let commands: CommandLayer

    var body: some View {
        screen.showsSyncProblem()
    }

    @ViewBuilder private var screen: some View {
        switch area {
        case .tracker:
            TrackerBoardView(commands: commands)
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
