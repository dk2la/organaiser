import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// Every shortcut of the app (`keys()` of the redesign prototype): what is used most, then the others in groups. All
/// come from `ShortcutList`.
struct ShortcutListView: View {
    let mostHeight: CGFloat
    @State private var contentHeight: CGFloat = 0
    @State private var position = ScrollPosition()
    @State private var offset: CGFloat = 0
    @FocusState private var isFocused: Bool

    private static let titleHeight: CGFloat = 38
    /// How far an arrow key scrolls: two rows.
    private static let step: CGFloat = 64

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(AppAction.showShortcuts.title)
                .font(PanelFont.title)
                .foregroundStyle(ColorRole.text.color)
                .accessibilityAddTraits(.isHeader)
                .frame(height: 23)
                .padding(.horizontal, 20)
                .padding(.top, 15)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(ShortcutList.sections) { ShortcutSection(section: $0) }
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 20)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollIndicators(.never)  // They would take their width from the columns.
            .scrollBounceBehavior(.basedOnSize)
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { offset = $1 }
            .frame(height: min(contentHeight, mostHeight - Self.titleHeight))
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
                position.scrollTo(y: max(offset + (press.key == .upArrow ? -Self.step : Self.step), 0))
                return .handled
            }
        }
        .task { isFocused = true }
        .accessibilityLabel(AppAction.showShortcuts.title)
    }
}

private struct ShortcutSection: View {
    let section: ShortcutList.Section

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let title = section.title {
                Text(title)
                    .font(PanelFont.group)
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 18)
                    .padding(.bottom, 1)
            }
            ForEach(pairs, id: \.first?.id) { pair in
                HStack(alignment: .top, spacing: 28) {
                    ShortcutRow(row: pair.first)
                    ShortcutRow(row: pair.count > 1 ? pair.last : nil)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if let note = section.note {
                Text(note)
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.textSecondary.color)
                    .padding(.top, Spacing.xSmall)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The rows of the grid, from left to right.
    private var pairs: [ArraySlice<ShortcutList.Row>] {
        stride(from: 0, to: section.rows.count, by: 2).map { section.rows[$0..<min($0 + 2, section.rows.count)] }
    }
}

private struct ShortcutRow: View {
    let row: ShortcutList.Row?

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.xSmall) {
            if let row {
                Text(row.title)
                    .font(TextRole.body.font)
                    .foregroundStyle(ColorRole.text.color)
                    .lineSpacing(4)
                    .padding(.vertical, 2)
                Spacer(minLength: 0)
                ForEach(row.keys, id: \.self) { KeyCap($0) }
            }
        }
        .padding(.vertical, Spacing.xSmall)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
