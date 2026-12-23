import OrganaiserCore
import OrganaiserDesign
import SwiftUI

/// The subtasks of the open Task: each opens its own page, and a field adds the next one. Nothing shows until the Task
/// has one or the first is being written. For the Mac and the iPhone.
struct TaskPageSubtasks: View {
    @Bindable var model: TaskPageModel
    /// Opens the page of a Task.
    let open: (OrganaiserCore.Task.ID) -> Void
    @FocusState private var isWriting: Bool
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if model.showsSubtasks {
            VStack(alignment: .leading, spacing: 0) {
                TaskPageSectionTitle("Subtasks", detail: model.subtaskProgress.map(Self.text))
                ForEach(model.subtasks) { subtask in
                    TaskPageSubtaskRow(subtask: subtask, model: model, open: open)
                }
                newSubtask
            }
            // The row's buttons draw their surface around the text, which lines up with the page.
            .onChange(of: model.isAddingSubtask, initial: true) { _, isAdding in
                if isAdding { isWriting = true }
            }
        }
    }

    private var newSubtask: some View {
        HStack(alignment: Self.lineAlignment, spacing: TrackerMetrics.current.iconSpacing) {
            TaskPropertyIconView(.symbol("plus"))
            // More than one line only for a moment: a pasted list becomes a subtask per line.
            TextField("Add subtask…", text: $model.newSubtask, prompt: prompt, axis: .vertical)
                .textFieldStyle(.plain)
                .font(TrackerMetrics.current.titleFont.font)
                .focused($isWriting)
                .onSubmit(add)
                .onChange(of: model.newSubtask) { _, text in
                    if text.contains(where: \.isNewline) { add() }
                }
                .onKeyPress(.escape) {
                    isWriting = false
                    return .handled
                }
        }
        .padding(.vertical, Spacing.small)
        .touchHeight()
        .contentShape(Rectangle())
        .onTapGesture { isWriting = true }
        .onChange(of: isWriting) { _, isWriting in
            if isWriting {
                model.isAddingSubtask = true
            } else if scenePhase == .active {  // Else the user left the app, not the field.
                _Concurrency.Task { await model.leaveNewSubtask() }
            }
        }
    }

    private var prompt: Text {
        Text("Add subtask…").foregroundStyle(ColorRole.trackerTextSecondary.color)
    }

    // On the iPhone an empty field of several lines has no baseline to line up with.
    #if os(macOS)
    private static let lineAlignment = VerticalAlignment.firstTextBaseline
    #else
    private static let lineAlignment = VerticalAlignment.center
    #endif

    private func add() {
        _Concurrency.Task { await model.addSubtasks() }
        isWriting = true  // Ready for the next one.
    }

    private static func text(of progress: TaskProgress) -> String {
        "\(progress.completed)/\(progress.total)" + (progress.isInPoints ? " points" : "")
    }
}

/// One subtask: its Status, which completes it, and its title, which opens it.
private struct TaskPageSubtaskRow: View {
    let subtask: TaskSummary
    let model: TaskPageModel
    let open: (OrganaiserCore.Task.ID) -> Void

    private var isClosed: Bool { subtask.status.category.isClosed }

    var body: some View {
        TaskPageItemRow {
            Button(action: toggle) {
                TaskPropertyIconView(.status(StatusMark(subtask.status, in: model.statuses)))
                    .touchHeight()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // A drawn icon has no baseline: this puts its middle at the middle of the letters.
            .alignmentGuide(.firstTextBaseline) { $0.height * 0.82 }
            .help(isClosed ? "Reopen" : "Complete")
            .accessibilityLabel("\(isClosed ? "Reopen" : "Complete") \(subtask.title)")
        } content: {
            Button { open(subtask.id) } label: {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.medium) {
                    Text(subtask.title)
                        .foregroundStyle((isClosed ? ColorRole.trackerTextSecondary : .text).color)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(subtask.key.description)
                        .font(TrackerMetrics.current.keyFont.font)
                        .monospacedDigit()
                        .foregroundStyle(ColorRole.trackerTextSecondary.color)
                }
                .touchHeight()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Subtask \(subtask.key.description), \(subtask.title), \(subtask.status.name)")
            .accessibilityHint("Opens the subtask")
        } actions: {
            Button("Open", systemImage: "arrow.up.left.and.arrow.down.right") { open(subtask.id) }
            Button(isClosed ? "Reopen" : "Complete", systemImage: isClosed ? "arrow.uturn.backward" : "checkmark") {
                toggle()
            }
            Divider()
            Button("Move Up", systemImage: "arrow.up") { move(by: -1) }
                .disabled(!model.canMoveSubtask(subtask.id, by: -1))
            Button("Move Down", systemImage: "arrow.down") { move(by: 1) }
                .disabled(!model.canMoveSubtask(subtask.id, by: 1))
            Divider()
            Button("Make It a Task of Its Own", systemImage: "arrow.up.right") {
                _Concurrency.Task { await model.detachSubtask(subtask.id) }
            }
        }
    }

    private func toggle() {
        _Concurrency.Task { await model.setSubtaskCompleted(subtask.id, !isClosed) }
    }

    private func move(by step: Int) {
        _Concurrency.Task { await model.moveSubtask(subtask.id, by: step) }
    }
}

/// The Task the open one is a subtask of, above its title.
struct TaskPageParent: View {
    let parent: TaskSummary
    let model: TaskPageModel
    let open: (OrganaiserCore.Task.ID) -> Void

    var body: some View {
        Button { open(parent.id) } label: {
            HStack(spacing: Spacing.small) {
                Text("Subtask of").foregroundStyle(ColorRole.trackerTextSecondary.color)
                TaskPropertyIconView(.status(StatusMark(parent.status, in: model.statuses)))
                Text(parent.title).foregroundStyle(ColorRole.text.color)
            }
            .font(TrackerMetrics.current.titleFont.font)
            .lineLimit(1)
        }
        .buttonStyle(TrackerButtonStyle())
        .padding(.leading, -Spacing.medium)  // Lines up with the title.
        .help("Open \(parent.key.description)")
        .accessibilityLabel("Subtask of \(parent.key.description), \(parent.title)")
        .contextMenu {
            Button("Open", systemImage: "arrow.up.left.and.arrow.down.right") { open(parent.id) }
            Button("Make This a Task of Its Own", systemImage: "arrow.up.right") {
                _Concurrency.Task { await model.detach() }
            }
        }
    }
}
