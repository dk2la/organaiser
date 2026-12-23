import SwiftUI

/// One line of a menu used with the keyboard: icon, name, a quiet detail and a checkmark for what is chosen.
struct MenuEntryLabel: View {
    var icon: TaskPropertyIcon?
    /// Whether an entry without an icon leaves its room, so that the names of a menu line up.
    var keepsIconRoom = true
    let name: String
    var detail: String?
    var isCurrent = false
    var isHighlighted = false
    let height: CGFloat

    @ScaledMetric(relativeTo: .body) private var iconSize = TrackerMetrics.current.iconSize

    var body: some View {
        HStack(spacing: TrackerMetrics.current.iconSpacing) {
            if let icon {
                TaskPropertyIconView(icon)
            } else if keepsIconRoom {
                Color.clear.frame(width: iconSize, height: 1)
            }
            Text(name).foregroundStyle(ColorRole.text.color)
            Spacer(minLength: Spacing.medium)
            if let detail {
                Text(detail)
                    .font(TrackerMetrics.current.valueFont.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
            }
            if isCurrent { Image(systemName: "checkmark").foregroundStyle(ColorRole.text.color) }
        }
        .font(TrackerMetrics.current.titleFont.font)
        .lineLimit(1)
        .padding(.horizontal, Spacing.medium)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .leading)
        .background {
            if isHighlighted {
                RoundedRectangle(cornerRadius: Radius.small).fill(ColorRole.trackerHighlight.color)
            }
        }
        .contentShape(Rectangle())
    }
}
