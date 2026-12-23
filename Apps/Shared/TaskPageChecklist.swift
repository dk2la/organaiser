#if os(macOS)
import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Checklist items of the Task page, each edited in place, and a field for the next one.
struct TaskPageChecklist: View {
    @Bindable var model: TaskPageModel
    let focus: FocusState<TaskPageField?>.Binding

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
                .padding(.bottom, Spacing.small)
            }
            ForEach(model.checklist) { item in
                TaskPageChecklistRow(item: item, model: model, focus: focus)
            }
            newItem
            if let promoted = model.promotedTask {
                Text("Now a Task of its own: \(promoted.key.description)")
                    .font(TextRole.callout.font)
                    .foregroundStyle(ColorRole.trackerTextSecondary.color)
                    .padding(.top, Spacing.small)
            }
        }
    }

    private var newItem: some View {
        HStack(alignment: .firstTextBaseline, spacing: TrackerMetrics.current.iconSpacing) {
            TaskPropertyIconView(.symbol("plus"))
            TextField("Add Checklist item…", text: $model.newItem)
                .textFieldStyle(.plain)
                .font(TrackerMetrics.current.titleFont.font)
                .focused(focus, equals: .newItem)
                .onSubmit {
                    _Concurrency.Task { await model.addItem() }
                    focus.wrappedValue = .newItem  // Ready for the next one.
                }
                .leavesOnEscape(focus)
        }
        .padding(.vertical, TaskPageChecklistRow.verticalPadding)
    }
}

/// One Checklist item: tick and text; the other actions are in its context menu and behind its button.
private struct TaskPageChecklistRow: View {
    let item: ChecklistItem
    let model: TaskPageModel
    let focus: FocusState<TaskPageField?>.Binding
    @State private var isHovered = false

    static let verticalPadding = Spacing.small

    private var style: ChecklistItemStyle { ChecklistItemStyle(isDone: item.isDone) }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: TrackerMetrics.current.iconSpacing) {
            Button {
                _Concurrency.Task { await model.setDone(item.id, !item.isDone) }
            } label: {
                Image(systemName: style.systemImage)
                    .foregroundStyle(style.tickUsesAccent ? AnyShapeStyle(.tint) : AnyShapeStyle(style.tickColor.color))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.isDone ? "Untick" : "Tick")
            TextField(
                "Checklist item",
                text: Binding { model.text(of: item.id) } set: { model.setText($0, of: item.id) },
                axis: .vertical
            )
            .textFieldStyle(.plain)
            .font(TrackerMetrics.current.titleFont.font)
            .strikethrough(style.isStruckThrough)
            .foregroundStyle(style.textColor.color)
            .focused(focus, equals: .item(item.id))
            .onSubmit { focus.wrappedValue = .newItem }
            .leavesOnEscape(focus)
            Menu("Actions", systemImage: "ellipsis") { actions }
                .labelStyle(.iconOnly)
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .opacity(isHovered ? 1 : 0)
        }
        .padding(.vertical, Self.verticalPadding)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu { actions }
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
#endif
