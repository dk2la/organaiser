import OrganaiserCore
import SwiftUI

/// The menu that sets a property of a Task: a field that filters while typing, the values, and for days a
/// calendar. The arrow keys move the highlight and Return chooses. Show it in a popover, over a list or in a
/// dialog; it only reports the choice, so close it in `onChoose`, unless it is a label: a Task can
/// have several, and the menu stays for the next one.
public struct PropertyMenu: View {
    @State private var model: PropertyMenuModel
    /// Where the pointer was last seen: entries that move under a resting pointer are not highlighted.
    @State private var pointer: CGPoint?
    @FocusState private var isFieldFocused: Bool
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = PropertyMenu.baseRowHeight
    private let onChoose: (PropertyChoice) -> Void

    private static let width: CGFloat = 256
    private static let widthForTasks: CGFloat = 400
    private static let baseRowHeight = max(TrackerMetrics.current.minimumTarget, 28)
    private static let mostRows = 10

    public init(_ model: PropertyMenuModel, onChoose: @escaping (PropertyChoice) -> Void) {
        _model = State(initialValue: model)
        self.onChoose = onChoose
    }

    public var body: some View {
        VStack(spacing: 0) {
            field
            Divider()
            if model.entries.isEmpty {
                Text("No matches")
                    .font(TrackerMetrics.current.titleFont.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .frame(maxWidth: .infinity, minHeight: rowHeight + 2 * Spacing.xSmall)
            } else {
                list
            }
            if model.isDate && model.text.isEmpty {
                Divider()
                calendar
            }
        }
        .frame(width: model.findsTasks ? Self.widthForTasks : Self.width)
        .defaultFocus($isFieldFocused, true)
        // As the menu appears its window may not take the focus yet.
        .task { isFieldFocused = true }
    }

    private var field: some View {
        TextField(model.prompt, text: $model.text)
            .textFieldStyle(.plain)
            .font(TrackerMetrics.current.titleFont.font)
            .padding(.horizontal, Spacing.large)
            .frame(minHeight: rowHeight + Spacing.medium)
            .focused($isFieldFocused)
            .onKeyPress(.upArrow) { moveHighlight(by: -1) }
            .onKeyPress(.downArrow) { moveHighlight(by: 1) }
            .onSubmit { chooseHighlighted() }
    }

    private var list: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(model.entries) { row($0) }
                }
                .padding(Spacing.xSmall)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: rowHeight * CGFloat(min(model.entries.count, Self.mostRows)) + 2 * Spacing.xSmall)
            .onChange(of: model.highlightedID, initial: true) { _, id in
                if let id { scroll.scrollTo(id) }
            }
        }
    }

    private func row(_ entry: PropertyMenuModel.Entry) -> some View {
        Button { choose(entry.choice) } label: {
            HStack(spacing: TrackerMetrics.current.iconSpacing) {
                TaskPropertyIconView(TaskPropertyIcon(entry.choice, statuses: model.statuses))
                Text(entry.name).foregroundStyle(ColorRole.text.color)
                Spacer(minLength: Spacing.medium)
                if let detail = entry.detail {
                    Text(detail)
                        .font(TrackerMetrics.current.valueFont.font)
                        .foregroundStyle(ColorRole.trackerTextSecondary.color)
                }
                if entry.isCurrent {
                    Image(systemName: "checkmark").foregroundStyle(ColorRole.text.color)
                }
            }
            .font(TrackerMetrics.current.titleFont.font)
            .lineLimit(1)
            .padding(.horizontal, Spacing.medium)
            .frame(maxWidth: .infinity, minHeight: rowHeight, maxHeight: rowHeight, alignment: .leading)
            .background {
                if entry.id == model.highlightedID {
                    RoundedRectangle(cornerRadius: Radius.small).fill(ColorRole.trackerHighlight.color)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onContinuousHover(coordinateSpace: .global) { phase in
            guard case .active(let location) = phase else { return }
            if let pointer, pointer != location { model.highlight(entry.id) }
            pointer = location
        }
        .accessibilityAddTraits(entry.isCurrent ? .isSelected : [])
        .id(entry.id)
    }

    private var calendar: some View {
        DatePicker(
            "Day",
            selection: Binding {
                (model.currentDay ?? Day(containing: .now, in: .current)).start(in: .current)
            } set: { date in
                onChoose(.day(Day(containing: date, in: .current)))
            },
            displayedComponents: .date
        )
        .datePickerStyle(.graphical)
        .labelsHidden()
        .padding(Spacing.medium)
    }

    private func moveHighlight(by step: Int) -> KeyPress.Result {
        model.moveHighlight(by: step)
        return .handled
    }

    private func choose(_ choice: PropertyChoice) {
        // Return and a click take the focus from the field, which the next label needs.
        if model.keepsOpen(after: choice) { isFieldFocused = true }
        onChoose(choice)
    }

    private func chooseHighlighted() {
        _Concurrency.Task {
            if let choice = await model.chooseHighlighted() { choose(choice) }
        }
    }
}
