import OrganaiserCore
import SwiftUI

/// How the Calendar shows Events. The user's choice is remembered on this device.
enum CalendarViewMode: String, CaseIterable, Identifiable {
    case week
    case month

    var id: Self { self }

    /// The iPhone shows one day of the week at a time (the prototype's Day view), the Mac the whole week.
    var title: String {
        switch self {
        #if os(iOS)
        case .week: "Day"
        #else
        case .week: "Week"
        #endif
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
        #if os(macOS)
        .screenBar("Calendar") {
            Picker("View", selection: $mode) {
                ForEach(CalendarViewMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        #else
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
        #endif
    }
}
