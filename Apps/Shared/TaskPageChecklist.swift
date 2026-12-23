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
                TaskPageSectionTitle("Checklist", detail: progress.description)
            }
            ForEach(model.checklist) { item in
                TaskPageChecklistRow(item: item, model: model, focus: focus)
            }
            newItem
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
    private var showsStruckText: Bool { style.isStruckThrough && focus.wrappedValue != .item(item.id) }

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
            // A field cannot strike its text through: while a done item is not edited, a text stands in for it. The
            // field stays, clear, and takes the clicks.
            .foregroundStyle(showsStruckText ? AnyShapeStyle(.clear) : AnyShapeStyle(style.textColor.color))
            .overlay(alignment: .topLeading) {
                if showsStruckText {
                    Text(model.text(of: item.id))
                        .font(TrackerMetrics.current.titleFont.font)
                        .strikethrough()
                        .foregroundStyle(style.textColor.color)
                        .fixedSize(horizontal: false, vertical: true)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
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
        Button("Promote to Subtask", systemImage: "arrow.up.forward.square") {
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
