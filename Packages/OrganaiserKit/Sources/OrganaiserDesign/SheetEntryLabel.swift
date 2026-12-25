#if os(iOS)
import SwiftUI

/// One line of a sheet to choose from: icon, name, a quiet detail and a checkmark for what is chosen.
struct SheetEntryLabel: View {
    var icon: TaskPropertyIcon?
    let name: String
    var detail: String?
    var isCurrent = false
    let height: CGFloat

    var body: some View {
        HStack(spacing: Spacing.large) {
            if let icon { TaskPropertyIconView(icon) }
            Text(name).foregroundStyle(ColorRole.text.color)
            Spacer(minLength: Spacing.medium)
            if let detail {
                Text(detail)
                    .font(TextRole.subheadline.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
            }
            if isCurrent {
                Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true)
            }
        }
        .font(TextRole.body.font)
        .multilineTextAlignment(.leading)
        .padding(.vertical, Spacing.small)
        .padding(.horizontal, Spacing.xLarge)
        .frame(maxWidth: .infinity, minHeight: height)
        .contentShape(Rectangle())
    }
}
#endif
