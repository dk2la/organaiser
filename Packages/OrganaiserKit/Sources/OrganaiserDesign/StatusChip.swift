import SwiftUI

/// A Status chip on the iPhone Tracker (prototype `.chip`): the Status name and its Task count; the
/// selected one is filled with the accent.
public struct StatusChip: View {
    private let name: String
    private let count: Int
    private let style: StatusChipStyle

    public init(_ name: String, count: Int, isSelected: Bool) {
        self.name = name
        self.count = count
        style = StatusChipStyle(isSelected: isSelected)
    }

    public var body: some View {
        HStack(spacing: Spacing.small) {
            Text(name).foregroundStyle(style.textColor.color)
            Text("\(count)")
                .font(TextRole.footnote.font)
                .monospacedDigit()
                .foregroundStyle(style.countColor.color.opacity(style.countOpacity))
        }
        .font(TextRole.subheadline.font)
        .lineLimit(1)
        .padding(.horizontal, Spacing.large)
        .padding(.vertical, Spacing.small)
        .background(
            style.usesAccentBackground ? AnyShapeStyle(.tint) : AnyShapeStyle(style.background.color),
            in: Capsule()
        )
        .contentShape(Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(style.usesAccentBackground ? .isSelected : [])
    }
}
