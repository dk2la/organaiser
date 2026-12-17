import OrganaiserCore
import SwiftUI

/// How the Calendar shows Events. The user's choice is remembered on this device.
enum CalendarViewMode: String, CaseIterable, Identifiable {
    case week
    case month

    var id: Self { self }

    var title: String {
        switch self {
        case .week: "Week"
        case .month: "Month"
        }
    }
}

/// The Calendar area: the week or month view, with a switch between them.
struct CalendarView: View {
    let commands: CommandLayer
    @AppStorage("calendar.viewMode") private var mode: CalendarViewMode = .week

    var body: some View {
        Group {
            switch mode {
            case .week:
                CalendarWeekView(commands: commands)
            case .month:
                CalendarMonthView(commands: commands)
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $mode) {
                    ForEach(CalendarViewMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
    }
}
