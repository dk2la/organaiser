import OrganaiserCore
import SwiftUI

/// Stands in for an Area until its real screen exists.
struct AreaPlaceholder: View {
    let area: Area

    var body: some View {
        ContentUnavailableView(area.title, systemImage: area.systemImage)
            .navigationTitle(area.title)
    }
}
