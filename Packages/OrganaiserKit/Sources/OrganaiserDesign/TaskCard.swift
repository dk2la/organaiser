import SwiftUI

/// The Task card (prototype `.card`): Task key, priority glyph and Project on top, the title, then the
/// pills. Used on the iPhone's board and in its search results.
public struct TaskCard: View {
    private let content: TaskCardContent

    public init(_ content: TaskCardContent) {
        self.content = content
    }

    private static let padding = EdgeInsets(top: 10, leading: Spacing.large, bottom: 10, trailing: Spacing.large)
    private static let radius = Radius.large
    private static let titleFont = TextRole.subheadline.font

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
