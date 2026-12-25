import OrganaiserCore
import SwiftUI

/// The menu that sets a property of a Task: a field that filters while typing, the values, and for days a
/// calendar. The arrow keys move the highlight and Return chooses. Show it in a popover, over a list or in a
/// dialog; it only reports the choice, so close it in `onChoose`, unless it is a label: a Task can
/// have several, and the menu stays for the next one.
public struct PropertyMenu: View {
    @State private var model: PropertyMenuModel
    @FocusState private var isFieldFocused: Bool
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = PropertyMenu.baseRowHeight
    private let onChoose: (PropertyChoice) -> Void

    private static let width: CGFloat = 256
    private static let widthForTasks: CGFloat = 400
    private static let baseRowHeight = max(TrackerMetrics.current.minimumTarget, 28)

    public init(_ model: PropertyMenuModel, onChoose: @escaping (PropertyChoice) -> Void) {
        _model = State(initialValue: model)
        self.onChoose = onChoose
    }

    public var body: some View {
        VStack(spacing: 0) {
            MenuField(
                prompt: model.prompt, text: $model.text, rowHeight: rowHeight,
                moveHighlight: { model.moveHighlight(by: $0) }, choose: chooseHighlighted
            )
            .focused($isFieldFocused)
            Divider()
            MenuList(
                model.entries, highlightedID: model.highlightedID, emptyText: "No matches", rowHeight: rowHeight,
                isCurrent: \.isCurrent, highlight: { model.highlight($0) }, choose: { choose($0.choice) },
                label: { entry in
                    MenuEntryLabel(
                        icon: TaskPropertyIcon(entry.choice, statuses: model.statuses), name: entry.name,
                        detail: entry.detail, isCurrent: entry.isCurrent,
                        isHighlighted: entry.id == model.highlightedID, height: rowHeight)
                })
            if model.isDate && model.text.isEmpty {
                Divider()
                MenuCalendar(day: model.currentDay) { onChoose(.day($0)) }.padding(Spacing.medium)
            }
        }
        .frame(width: model.findsTasks ? Self.widthForTasks : Self.width)
        .defaultFocus($isFieldFocused, true)
        // As the menu appears its window may not take the focus yet.
        .task { isFieldFocused = true }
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
