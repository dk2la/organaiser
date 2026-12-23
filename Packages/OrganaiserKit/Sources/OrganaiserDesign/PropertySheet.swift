#if os(iOS)
import OrganaiserCore
import SwiftUI

/// The iPhone's `PropertyMenu`: a sheet that sets a property of a Task. It lists the values in rows, as high as it
/// needs to be; for days it reads typed words and shows a calendar. It only reports the choice, so close it in
/// `onChoose`, unless it is a label: a Task can have several, and the sheet stays until the user is done.
public struct PropertySheet: View {
    @State private var model: PropertyMenuModel
    @State private var height: CGFloat
    @FocusState private var isFieldFocused: Bool
    @ScaledMetric(relativeTo: .body) private var rowHeight: CGFloat = PropertySheet.baseRowHeight
    @Environment(\.dismiss) private var dismiss
    private let onChoose: (PropertyChoice) -> Void

    private static let baseRowHeight: CGFloat = 48
    private static let calendarHeight: CGFloat = 330

    public init(_ model: PropertyMenuModel, onChoose: @escaping (PropertyChoice) -> Void) {
        _model = State(initialValue: model)
        self.onChoose = onChoose
        // Close to what will be measured, so that the sheet hardly changes while it comes up.
        let rows = CGFloat(max(model.entries.count, model.isDate ? 5 : model.findsTasks ? 7 : 1)) * Self.baseRowHeight
        let rest = Self.baseRowHeight * (model.offersSearch ? 2 : 1) + Spacing.xxLarge
        _height = State(initialValue: rows + rest + (model.isDate ? Self.calendarHeight : 0))
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(model.title)
                    .font(TextRole.headline.font)
                    .foregroundStyle(ColorRole.text.color)
                    .frame(maxWidth: .infinity)
                    .padding(.top, Spacing.xxLarge)
                    .padding(.bottom, Spacing.large)
                    .accessibilityAddTraits(.isHeader)
                    .overlay(alignment: .trailing) {
                        if model.takesSeveral {
                            Button("Done") { dismiss() }
                                .font(TextRole.headline.font)
                                .frame(minHeight: TrackerMetrics.current.minimumTarget)
                                .padding(.horizontal, Spacing.xLarge)
                                .padding(.top, Spacing.medium)
                        }
                    }
                if model.offersSearch { field }
                ForEach(model.entries) { row($0) }
                if model.entries.isEmpty && !model.text.isEmpty {
                    Text(model.isDate ? "No day is called that" : "No matches")
                        .font(TextRole.body.font)
                        .foregroundStyle(ColorRole.trackerTextSecondary.color)
                        .frame(maxWidth: .infinity, minHeight: rowHeight)
                }
                if model.isDate && model.text.isEmpty { calendar }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                // While the user types the sheet stays as it is.
                if model.text.isEmpty { self.height = height }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(ColorRole.card.color)
    }

    private var field: some View {
        TextField(model.searchPrompt, text: $model.text)
            .font(TextRole.body.font)
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused($isFieldFocused)
            .onSubmit { chooseHighlighted() }
            .padding(.horizontal, Spacing.large)
            .frame(minHeight: TrackerMetrics.current.minimumTarget)
            .background(ColorRole.trackerHighlight.color, in: RoundedRectangle(cornerRadius: Radius.large))
            .padding(.horizontal, Spacing.xLarge)
            .padding(.bottom, Spacing.medium)
    }

    private func row(_ entry: PropertyMenuModel.Entry) -> some View {
        Button { choose(entry.choice) } label: {
            HStack(spacing: Spacing.large) {
                TaskPropertyIconView(TaskPropertyIcon(entry.choice, statuses: model.statuses))
                Text(entry.name).foregroundStyle(ColorRole.text.color)
                Spacer(minLength: Spacing.medium)
                if let detail = detail(of: entry) {
                    Text(detail)
                        .font(TextRole.subheadline.font)
                        .foregroundStyle(ColorRole.trackerTextSecondary.color)
                }
                if entry.isCurrent {
                    Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true)
                }
            }
            .font(TextRole.body.font)
            .multilineTextAlignment(.leading)
            .padding(.vertical, Spacing.small)
            .padding(.horizontal, Spacing.xLarge)
            .frame(maxWidth: .infinity, minHeight: rowHeight)
            .contentShape(Rectangle())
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

    private var calendar: some View {
        DatePicker(
            "Day",
            selection: Binding {
                (model.currentDay ?? Day(containing: .now, in: .current)).start(in: .current)
            } set: { date in
                choose(.day(Day(containing: date, in: .current)))
            },
            displayedComponents: .date
        )
        .datePickerStyle(.graphical)
        .labelsHidden()
        .padding(.horizontal, Spacing.large)
        .padding(.bottom, Spacing.medium)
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
