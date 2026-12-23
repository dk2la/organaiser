import OrganaiserCore
import SwiftUI

/// How the open view arranges its Tasks and what rows and cards show. Every change shows at once.
public struct DisplayOptionsMenu: View {
    private let options: ViewOptionsModel

    private static let width: CGFloat = 300

    public init(_ options: ViewOptionsModel) {
        self.options = options
    }

    public var body: some View {
        let isBoard = options.layout == .board
        VStack(alignment: .leading, spacing: Spacing.large) {
            VStack(spacing: Spacing.medium) {
                picker(isBoard ? "Columns" : "Grouping", options.groupings) { options.select(grouping: $0) }
                if !options.subgroupings.isEmpty {
                    picker(isBoard ? "Swimlanes" : "Sub-grouping", options.subgroupings) {
                        options.select(subgrouping: $0)
                    }
                }
                picker("Ordering", options.orderings) { options.select(ordering: $0) }
                picker("Closed Tasks", options.closedTasks) { options.select(closedTasks: $0) }
                if !options.subgroupings.isEmpty {  // The Tasks are grouped.
                    line(isBoard ? "Show empty columns" : "Show empty groups") {
                        Toggle(isBoard ? "Show empty columns" : "Show empty groups", isOn: Binding {
                            options.showsEmptyGroups
                        } set: {
                            options.setShowsEmptyGroups($0)
                        })
                        .labelsHidden()
                        .toggleStyle(.switch)
                        #if os(macOS)
                        .controlSize(.mini)
                        #endif
                    }
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: Spacing.medium) {
                Text(isBoard ? "Shown on cards" : "Shown on rows")
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .accessibilityAddTraits(.isHeader)
                WrappingLayout(spacing: Spacing.small) {
                    ForEach(options.visibleProperties) { property in
                        if let known = property.value?.known {
                            Button(property.name) { options.toggle(known) }
                                .buttonStyle(PropertyChipStyle(isOn: property.isSelected))
                                .accessibilityAddTraits(property.isSelected ? .isSelected : [])
                        }
                    }
                }
            }
        }
        .font(TrackerMetrics.current.titleFont.font)
        .foregroundStyle(ColorRole.text.color)
        .padding(Spacing.xLarge)
        #if os(macOS)
        .frame(width: Self.width)
        #endif
        .task { await options.load() }  // Which properties the Projects of the view use.
    }

    private func picker<Value>(
        _ title: String, _ choices: [DisplayOption<Value>], select: @escaping (DisplayOption<Value>) -> Void
    ) -> some View {
        line(title) {
            Picker(title, selection: Binding {
                choices.first(where: \.isSelected)?.id ?? ""
            } set: { id in
                if let choice = choices.first(where: { $0.id == id }) { select(choice) }
            }) {
                ForEach(choices) { Text($0.name).tag($0.id) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        }
    }

    private func line(_ title: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(title).accessibilityHidden(true)
            Spacer(minLength: Spacing.medium)
            control()
        }
        .frame(minHeight: TrackerMetrics.current.minimumTarget)
    }
}

/// A property that shows on rows and cards, or not.
private struct PropertyChipStyle: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.small)
        configuration.label
            .font(TrackerMetrics.current.valueFont.font)
            .foregroundStyle((isOn ? ColorRole.text : .trackerTextSecondary).color)
            .padding(.horizontal, Spacing.medium)
            .frame(minHeight: TrackerMetrics.current.minimumTarget)
            .background {
                shape.fill((isOn ? ColorRole.trackerHighlight : .card).color)
                    .overlay { if !isOn { shape.strokeBorder(ColorRole.trackerBorder.color) } }
                    .padding(.vertical, TrackerMetrics.current.chipInset)
            }
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
