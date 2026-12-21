import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The Task's Checklist items: tick, edit in place, reorder (drag in a list, or Move Up/Down in the context
/// menu), remove, or promote one to its own Task; then a field to add one.
struct ChecklistRows: View {
    @Bindable var model: TaskDetailModel

    var body: some View {
        ForEach(model.checklist) { item in
            ChecklistItemRow(item: item, model: model)
        }
        .onMove { source, destination in
            _Concurrency.Task { await model.move(fromOffsets: source, toOffset: destination) }
        }
        HStack {
            TextField("Add a Checklist item", text: $model.newChecklistItemTitle)
                .onSubmit { _Concurrency.Task { await model.addChecklistItem() } }
            Button("Add", systemImage: "plus.circle.fill") {
                _Concurrency.Task { await model.addChecklistItem() }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .disabled(model.newChecklistItemTitle.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
}

/// One Checklist item; a completed one is struck through and dimmed.
struct ChecklistItemRow: View {
    let item: ChecklistItem
    let model: TaskDetailModel
    @State private var title: String

    init(item: ChecklistItem, model: TaskDetailModel) {
        self.item = item
        self.model = model
        _title = State(initialValue: item.title)
    }

    private var style: ChecklistItemStyle { ChecklistItemStyle(isDone: item.isDone) }

    var body: some View {
        HStack {
            Button(item.isDone ? "Untick" : "Tick", systemImage: style.systemImage) {
                _Concurrency.Task { await model.setDone(item, !item.isDone) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(style.tickUsesAccent ? AnyShapeStyle(.tint) : AnyShapeStyle(style.tickColor.color))
            TextField("Checklist item", text: $title)
                .textFieldStyle(.plain)
                .strikethrough(style.isStruckThrough)
                .foregroundStyle(style.textColor.color)
                .onSubmit { commitTitle() }
        }
        .onChange(of: item.title) { _, newValue in title = newValue }
        .contextMenu { actions }
        #if os(iOS)
        .swipeActions(edge: .trailing) {
            Button("Remove", systemImage: "trash", role: .destructive) {
                _Concurrency.Task { await model.remove(item) }
            }
            Button("Promote to Task", systemImage: "arrow.up.forward.square") {
                _Concurrency.Task { await model.promote(item) }
            }
        }
        #endif
    }

    @ViewBuilder private var actions: some View {
        Button("Promote to Task", systemImage: "arrow.up.forward.square") {
            _Concurrency.Task { await model.promote(item) }
        }
        let index = model.checklist.firstIndex(of: item) ?? 0
        Button("Move Up", systemImage: "arrow.up") {
            _Concurrency.Task { await model.move(item, to: index - 1) }
        }
        .disabled(index == 0)
        Button("Move Down", systemImage: "arrow.down") {
            _Concurrency.Task { await model.move(item, to: index + 1) }
        }
        .disabled(index == model.checklist.count - 1)
        Divider()
        Button("Remove", systemImage: "trash", role: .destructive) {
            _Concurrency.Task { await model.remove(item) }
        }
    }

    private func commitTitle() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            title = item.title
            return
        }
        _Concurrency.Task { await model.rename(item, to: title) }
    }
}
