import OrganaiserCore
import SwiftUI

/// The calendar below the days of a menu.
struct MenuCalendar: View {
    /// The day that is marked; today without one.
    let day: Day?
    let choose: (Day) -> Void

    var body: some View {
        DatePicker(
            "Day",
            selection: Binding {
                (day ?? Day(containing: .now, in: .current)).start(in: .current)
            } set: { date in
                choose(Day(containing: date, in: .current))
            },
            displayedComponents: .date
        )
        .datePickerStyle(.graphical)
        .labelsHidden()
    }
}
