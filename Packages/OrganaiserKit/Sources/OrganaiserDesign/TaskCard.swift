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

/// Lays its subviews out left to right, starting a new line when the next one does not fit.
private struct WrappingLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(for: subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var top = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var left = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: left, y: top), proposal: ProposedViewSize(size))
                left += size.width + spacing
            }
            top += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(for subviews: Subviews, width maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if !row.indices.isEmpty && needed > maxWidth {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}
