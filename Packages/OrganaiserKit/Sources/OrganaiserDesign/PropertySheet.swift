#if os(iOS)
import OrganaiserCore
import SwiftUI

/// The iPhone's `PropertyMenu`: a sheet that sets a property of a Task. It lists the values in rows, as high as it
/// needs to be; for days it reads typed words and shows a calendar. It only reports the choice, so close it in
/// `onChoose`, unless it is a label: a Task can have several, and the sheet stays until the user is done.
public struct PropertySheet: View {
    @State private var model: PropertyMenuModel
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = PropertySheet.baseRowHeight
    @Environment(\.dismiss) private var dismiss
    private let onChoose: (PropertyChoice) -> Void

    private static let baseRowHeight: CGFloat = 48
    private static let calendarHeight: CGFloat = 330

    public init(_ model: PropertyMenuModel, onChoose: @escaping (PropertyChoice) -> Void) {
        _model = State(initialValue: model)
        self.onChoose = onChoose
    }

    /// Close to what will be measured.
    private var height: CGFloat {
        let rows = CGFloat(max(model.entries.count, model.isDate ? 5 : model.findsTasks ? 7 : 1)) * Self.baseRowHeight
        let rest = Self.baseRowHeight * (model.offersSearch ? 2 : 1) + Spacing.xxLarge
        return rows + rest + (model.isDate ? Self.calendarHeight : 0)
    }

    public var body: some View {
        MenuSheet(
            model.title, height: height, keepsHeight: !model.text.isEmpty,
            done: model.takesSeveral ? { dismiss() } : nil
        ) {
            if model.offersSearch {
                SheetField(prompt: model.searchPrompt, text: $model.text, choose: chooseHighlighted)
            }
            ForEach(model.entries) { row($0) }
            if model.entries.isEmpty && !model.text.isEmpty {
                Text(model.isDate ? "No day is called that" : "No matches")
                    .font(TextRole.body.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .frame(maxWidth: .infinity, minHeight: rowHeight)
            }
            if model.isDate && model.text.isEmpty {
                MenuCalendar(day: model.currentDay) { choose(.day($0)) }
                    .padding(.horizontal, Spacing.large)
                    .padding(.bottom, Spacing.medium)
            }
        }
    }

    private func row(_ entry: PropertyMenuModel.Entry) -> some View {
        Button { choose(entry.choice) } label: {
            SheetEntryLabel(
                icon: TaskPropertyIcon(entry.choice, statuses: model.statuses), name: entry.name,
                detail: detail(of: entry), isCurrent: entry.isCurrent, height: rowHeight)
        }
        .buttonStyle(TrackerRowButtonStyle())
        .accessibilityAddTraits(entry.isCurrent ? .isSelected : [])
    }

    /// The Mac shows shortcuts here.
    private func detail(of entry: PropertyMenuModel.Entry) -> String? {
        switch entry.choice {
        case .property, .subtask, .connection: nil
        default: entry.detail
        }
    }

    private func choose(_ choice: PropertyChoice) {
        model.keepsOpen(after: choice)
        onChoose(choice)
    }

    private func chooseHighlighted() {
        _Concurrency.Task {
            if let choice = await model.chooseHighlighted() { choose(choice) }
        }
    }
}
#endif
