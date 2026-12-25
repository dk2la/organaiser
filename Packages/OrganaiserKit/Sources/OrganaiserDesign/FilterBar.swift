import OrganaiserCore
import SwiftUI

/// The filter of the open view, over its Tasks: a chip for each condition, whose property, operator and values each
/// open a menu in place. It takes no room while there is no filter, unless something stands at its end.
public struct FilterBar<Trailing: View>: View {
    private let options: ViewOptionsModel
    private let menu: FilterMenuModel?
    private let open: (FilterMenuModel.Step) -> Void
    private let close: () -> Void
    private let showsWithoutFilter: Bool
    private let trailing: Trailing

    /// - Parameters:
    ///   - menu: the open filter menu; the bar shows it when it stands at one of its parts.
    ///   - open: opens the menu at a part.
    ///   - showsWithoutFilter: whether the bar is there for `trailing` alone.
    ///   - trailing: stands at the end of the bar, such as buttons that keep the changes of a Saved view.
    public init(
        _ options: ViewOptionsModel, menu: FilterMenuModel?, open: @escaping (FilterMenuModel.Step) -> Void,
        close: @escaping () -> Void, showsWithoutFilter: Bool = false,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.options = options
        self.menu = menu
        self.open = open
        self.close = close
        self.showsWithoutFilter = showsWithoutFilter
        self.trailing = trailing()
    }

    /// Where the chips take several lines, `trailing` stands beside the first.
    private static var alignment: VerticalAlignment {
        #if os(macOS)
        .top
        #else
        .center
        #endif
    }

    public var body: some View {
        let content = FilterBarContent(options, hidden: menu?.newCondition)
        if !content.isEmpty || showsWithoutFilter {
            HStack(alignment: Self.alignment, spacing: Spacing.large) {
                #if os(macOS)
                WrappingLayout(spacing: Spacing.small) { parts(content) }
                    .frame(maxWidth: .infinity, alignment: .leading)
                #else
                // One line: the Tasks need the height.
                ScrollView(.horizontal) {
                    HStack(spacing: Spacing.small) { parts(content) }.padding(.horizontal, Spacing.xLarge)
                }
                .scrollIndicators(.never)
                #endif
                trailing
            }
            .font(TrackerMetrics.current.valueFont.font)
            .task { await options.followUpdates() }  // The names in the sentences.
        }
    }

    @ViewBuilder
    private func parts(_ content: FilterBarContent) -> some View {
        ForEach(content.chips) { chip($0) }
        ForEach(content.groups) { group($0) }
        if let match = content.match {
            part(.match, spoken: match) { Text(match) }
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
        }
        Button("Add filter", systemImage: "plus") { open(.add) }
            .buttonStyle(TrackerAddButtonStyle())
            .filterMenu(menu, at: .bar(.add), close: close)
    }

    private func chip(_ chip: FilterBarContent.Chip) -> some View {
        HStack(spacing: 0) {
            if chip.canBeEdited {
                part(.property(chip.id), spoken: "Property: \(chip.property)") {
                    if let icon = chip.icon { TaskPropertyIconView(icon) }
                    Text(chip.property)
                }
                part(.filterOperator(chip.id), spoken: "Comparison: \(chip.operator)") {
                    Text(chip.operator).foregroundStyle(ColorRole.trackerTextSecondary.color)
                }
                if !chip.values.isEmpty {
                    part(.values(chip.id), spoken: "Values: \(chip.values.map(\.text).joined(separator: ", "))") {
                        ForEach(chip.values, id: \.self) { value in
                            HStack(spacing: Spacing.xSmall) {
                                if let icon = value.icon { TaskPropertyIconView(icon) }
                                Text(value.text)
                            }
                        }
                    }
                }
            } else {
                Text(chip.spoken).padding(.horizontal, Spacing.small)
            }
            removeButton("Remove filter \(chip.spoken)") { options.removeCondition(chip.id) }
        }
        .filterChip()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(chip.spoken)
    }

    /// Conditions within conditions, which an Agent can make: they can be read and removed.
    private func group(_ group: FilterGroupSentence) -> some View {
        HStack(spacing: 0) {
            Text(group.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 420)
                .fixedSize()
                .padding(.leading, Spacing.medium)
                .help(group.text)
            removeButton("Remove filter \(group.text)") { options.removeGroup(group.id) }
        }
        .filterChip()
    }

    private func part(
        _ step: FilterMenuModel.Step, spoken: String, @ViewBuilder label: () -> some View
    ) -> some View {
        Button { open(step) } label: {
            // A chip shows whole or goes to the next line.
            HStack(spacing: Spacing.small) { label() }.fixedSize()
        }
        .buttonStyle(FilterPartStyle(isOpen: menu?.place == .bar(step) && menu?.step != nil))
        .accessibilityLabel(spoken)
        .filterMenu(menu, at: .bar(step), close: close)
    }

    private func removeButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark").imageScale(.small).foregroundStyle(ColorRole.trackerTextSecondary.color)
                .padding(.horizontal, TrackerMetrics.current.chipInset)
        }
        .buttonStyle(FilterPartStyle(isOpen: false))
        .accessibilityLabel(title)
    }
}

/// A part of a filter: it lights up under the pointer and while its menu is open.
private struct FilterPartStyle: ButtonStyle {
    let isOpen: Bool
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1)
            .padding(.horizontal, Spacing.small)
            .frame(minHeight: TrackerMetrics.current.minimumTarget)
            .background {
                if isHovered || isOpen || configuration.isPressed {
                    RoundedRectangle(cornerRadius: Radius.small).fill(ColorRole.trackerHighlight.color)
                        .padding(.vertical, TrackerMetrics.current.chipInset)
                }
            }
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
    }
}

private extension View {
    func filterChip() -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control)
        return foregroundStyle(ColorRole.text.color)
            .background {
                shape.fill(ColorRole.card.color)
                    .overlay { shape.strokeBorder(ColorRole.trackerBorder.color) }
                    .padding(.vertical, TrackerMetrics.current.chipInset)
            }
    }
}
