import OrganaiserCore
import SwiftUI

/// Chooses a day for a filter.
struct FilterCalendar: View {
    let model: FilterMenuModel

    var body: some View {
        DatePicker(
            "Day",
            selection: Binding {
                (model.chosenDay ?? Day(containing: .now, in: .current)).start(in: .current)
            } set: { date in
                model.choose(Day(containing: date, in: .current))
            },
            displayedComponents: .date
        )
        .datePickerStyle(.graphical)
        .labelsHidden()
        .padding(Spacing.medium)
    }
}
