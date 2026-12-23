import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Checklist items of the Task page, each edited in place, and a field for the next one.
struct PhoneTaskChecklist: View {
    @Bindable var model: TaskPageModel
    let focus: FocusState<PhoneTaskField?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let progress = model.details?.task.checklistProgress {
                HStack(spacing: Spacing.medium) {
                    Text("Checklist")
                        .font(TrackerMetrics.current.headerFont.font)
                        .foregroundStyle(ColorRole.text.color)
                        .accessibilityAddTraits(.isHeader)
                    Text(progress.description)
                        .font(TrackerMetrics.current.keyFont.font)
                        .monospacedDigit()
                        .foregroundStyle(ColorRole.trackerTextSecondary.color)
                }
            }
            ForEach(model.checklist) { PhoneChecklistRow(item: $0, model: model, focus: focus) }
            newItem
            if let promoted = model.promotedTask {
                Text("Now a Task of its own: \(promoted.key.description)")
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
            }
        }
    }

    private var prompt: Text {
        Text("Add Checklist item…").foregroundStyle(ColorRole.trackerTextSecondary.color)
    }

    private var newItem: some View {
        HStack(spacing: PhoneChecklistRow.spacing) {
            Image(systemName: "plus")
                .font(TextRole.title3.font)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
                .frame(minWidth: PhoneChecklistRow.tickWidth)
                .accessibilityHidden(true)
            // Return adds the item and keeps the keyboard for the next one.
            TextField("Add Checklist item…", text: $model.newItem, prompt: prompt, axis: .vertical)
                .endsOnReturn($model.newItem) { _Concurrency.Task { await model.addItem() } }
                .font(TextRole.body.font)
                .submitLabel(.next)
                .focused(focus, equals: .newItem)
        }
        .frame(minHeight: TrackerMetrics.current.minimumTarget)
        .contentShape(Rectangle())
        .onTapGesture { focus.wrappedValue = .newItem }
    }
}

/// One Checklist item: tick, text, and a menu for the rest.
private struct PhoneChecklistRow: View {
    let item: ChecklistItem
    let model: TaskPageModel
    let focus: FocusState<PhoneTaskField?>.Binding

    static let spacing = Spacing.mediumPlus
    static let tickWidth: CGFloat = 26

    private var style: ChecklistItemStyle { ChecklistItemStyle(isDone: item.isDone) }
    private var isEditing: Bool { focus.wrappedValue == .item(item.id) }

    var body: some View {
        HStack(spacing: Self.spacing) {
            Button {
                _Concurrency.Task { await model.setDone(item.id, !item.isDone) }
            } label: {
                Image(systemName: style.systemImage)
                    .font(TextRole.title3.font)
                    .foregroundStyle(style.tickUsesAccent ? AnyShapeStyle(.tint) : AnyShapeStyle(style.tickColor.color))
                    .frame(minWidth: Self.tickWidth, minHeight: TrackerMetrics.current.minimumTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.isDone ? "Untick" : "Tick")
            .accessibilityValue(item.title)
            text
            Menu("Actions for \(item.title)", systemImage: "ellipsis") { actions }
                .labelStyle(.iconOnly)
                .foregroundStyle(ColorRole.trackerTextSecondary.color)
                .frame(minWidth: TrackerMetrics.current.minimumTarget, minHeight: TrackerMetrics.current.minimumTarget)
        }
        .sensoryFeedback(.selection, trigger: item.isDone)
    }

    private var text: some View {
        let title = Binding { model.text(of: item.id) } set: { model.setText($0, of: item.id) }
        return TextField("Checklist item", text: title, axis: .vertical)
            .endsOnReturn(title) { focus.wrappedValue = .newItem }
            .font(TextRole.body.font)
            .foregroundStyle(style.textColor.color)
            .submitLabel(.next)
            .focused(focus, equals: .item(item.id))
            // A text field cannot strike its text through, so a done item shows a text over it.
            .opacity(style.isStruckThrough && !isEditing ? 0 : 1)
            .overlay(alignment: .leading) {
                if style.isStruckThrough && !isEditing {
                    Text(model.text(of: item.id))
                        .font(TextRole.body.font)
                        .strikethrough()
                        .foregroundStyle(style.textColor.color)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var actions: some View {
        Button("Promote to Task", systemImage: "arrow.up.forward.square") {
            _Concurrency.Task { await model.promoteItem(item.id) }
        }
        Button("Move Up", systemImage: "arrow.up") {
            _Concurrency.Task { await model.moveItem(item.id, by: -1) }
        }
        .disabled(!model.canMoveItem(item.id, by: -1))
        Button("Move Down", systemImage: "arrow.down") {
            _Concurrency.Task { await model.moveItem(item.id, by: 1) }
        }
        .disabled(!model.canMoveItem(item.id, by: 1))
        Divider()
        Button("Remove", systemImage: "trash", role: .destructive) {
            _Concurrency.Task { await model.removeItem(item.id) }
        }
    }
}
