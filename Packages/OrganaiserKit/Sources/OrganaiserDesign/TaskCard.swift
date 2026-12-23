import SwiftUI

/// The Task card (prototype `.card`): Task key, priority glyph and Project on top, the title, then the
/// pills. Used on the board and in search results, on Mac and iPhone.
public struct TaskCard: View {
    private let content: TaskCardContent
    private let isSelected: Bool

    /// - Parameter isSelected: outlines the card in the accent color (the Task the detail shows).
    public init(_ content: TaskCardContent, isSelected: Bool = false) {
        self.content = content
        self.isSelected = isSelected
    }

    #if os(macOS)
    private static let padding = EdgeInsets(top: Spacing.medium, leading: 10, bottom: Spacing.medium, trailing: 10)
    private static let radius = Radius.card
    private static let titleFont = TextRole.body.font
    #else
    private static let padding = EdgeInsets(top: 10, leading: Spacing.large, bottom: 10, trailing: Spacing.large)
    private static let radius = Radius.large
    private static let titleFont = TextRole.subheadline.font
    #endif

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small - 1) {
            HStack(spacing: Spacing.small) {
                TaskKeyLabel(content.key)
                if let priority = content.priority {
                    Image(systemName: priority.systemImage)
                        .font(TextRole.caption2.font.weight(.bold))
                        .foregroundStyle(priority.color.color)
                        .accessibilityLabel(priority.accessibilityLabel)
                }
                Spacer(minLength: Spacing.xSmall)
                projectLabel
            }
            if let earlierKeys = content.earlierKeys {
                Text(earlierKeys)
                    .font(TextRole.caption2.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
            }
            Text(content.title)
                .font(Self.titleFont)
                .foregroundStyle(ColorRole.text.color)
                .multilineTextAlignment(.leading)
            if !content.pills.isEmpty {
                PillRow(pills: content.pills)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Self.padding)
        .background(ColorRole.card.color, in: RoundedRectangle(cornerRadius: Self.radius))
        .shadow(color: ColorRole.shadowCard.color, radius: 1, y: 1)
        .overlay {
            if isSelected {
                RoundedRectangle(cornerRadius: Self.radius).strokeBorder(.tint, lineWidth: 2)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: Self.radius))
        .accessibilityElement(children: .combine)
    }

    private var projectLabel: some View {
        HStack(spacing: Spacing.xSmall) {
            if let systemImage = content.project.systemImage {
                Image(systemName: systemImage).imageScale(.small)
            }
            Text(content.project.text).lineLimit(1)
        }
        .font(TextRole.caption.font)
        .foregroundStyle(ColorRole.textSecondary.color)
    }
}

/// Pills that wrap onto more lines when the card is narrow (prototype `.meta`: wrap, 4 pt gaps).
private struct PillRow: View {
    let pills: [PillContent]

    var body: some View {
        WrappingLayout(spacing: Spacing.xSmall) {
            ForEach(pills, id: \.self) { Pill($0) }
        }
    }
}
