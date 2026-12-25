import OrganaiserCore
import SwiftUI

/// The screen of one Area, used by the Mac sidebar and the iPhone tab bar alike. The iPhone's Tracker is not here:
/// `PhoneTracker` brings its own navigation.
struct AreaView: View {
    let area: Area
    let commands: CommandLayer
    #if os(macOS)
    @Environment(TaskActionsModel.self) private var actions: TaskActionsModel?
    @Environment(AppNavigator.self) private var navigator: AppNavigator?
    #endif

    var body: some View {
        screen.showsSyncProblem()
    }

    @ViewBuilder private var screen: some View {
        switch area {
        case .tracker:
            #if os(macOS)
            if let actions { TrackerView(actions: actions) }
            #endif
        case .calendar:
            CalendarView(commands: commands)
        case .capture:
            CaptureView(commands: commands)
        case .activityLog:
            ActivityLogView(commands: commands)
        case .notes:
            #if os(macOS)
            if let actions, let navigator { NoteListView(actions: actions, navigator: navigator) }
            #else
            NoteListView(commands: commands)
            #endif
        case .trash:
            TrashView(commands: commands)
        }
    }
}
