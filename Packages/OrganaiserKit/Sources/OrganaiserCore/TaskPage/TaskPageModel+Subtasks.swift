import Foundation

/// The subtasks of the Task, and the Task it is a subtask of.
extension TaskPageModel {
    public var subtasks: [TaskSummary] { details?.subtasks ?? [] }

    /// How much of the subtasks is done; nil when there are none, or all are canceled.
    public var subtaskProgress: TaskProgress? { details?.progress }

    public var parent: TaskSummary? { details?.parent }

    /// Whether the page shows subtasks: there are some, or the first one is being written.
    public var showsSubtasks: Bool { !subtasks.isEmpty || isAddingSubtask }

    // MARK: Adding

    /// Adds what is in `newSubtask` and empties the field for the next one. A pasted list becomes one subtask per line,
    /// as one change.
    public func addSubtasks() async {
        let text = newSubtask
        guard let command = newSubtasksCommand else { return }
        newSubtask = ""
        await run(command) {
            if newSubtask.isEmpty { newSubtask = text }
        }
    }

    var newSubtasksCommand: CreateTasks? {
        let text = newSubtask.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        // What marks a line of a list is part of a title that was typed.
        let titles = text.contains(where: \.isNewline) ? PastedList.titles(in: text) : [text]
        guard !titles.isEmpty else { return nil }
        return CreateTasks(titles.map { NewTask(title: $0, fields: TaskFields(parent: reference)) })
    }

    /// The field for a new subtask was left: saves what is in it, and an empty first one goes away.
    public func leaveNewSubtask() async {
        isAddingSubtask = false
        await addSubtasks()
    }

    // MARK: Changing

    public func canMoveSubtask(_ subtask: Task.ID, by step: Int) -> Bool {
        subtasks.firstIndex { $0.id == subtask }.map { subtasks.indices.contains($0 + step) } ?? false
    }

    /// Moves the subtask among the others, in the Manual order that every view shares.
    public func moveSubtask(_ subtask: Task.ID, by step: Int) async {
        guard step != 0, canMoveSubtask(subtask, by: step),
              let index = subtasks.firstIndex(where: { $0.id == subtask }) else { return }
        await moveSubtask(subtask, to: subtasks[index + step].id)
    }

    /// Puts the subtask where `other` is, which makes room for it.
    public func moveSubtask(_ subtask: Task.ID, to other: Task.ID) async {
        guard subtask != other, let old = subtasks.firstIndex(where: { $0.id == subtask }),
              let new = subtasks.firstIndex(where: { $0.id == other }) else { return }
        let (moved, neighbour) = ([subtask.uuidString], other.uuidString)
        await run(new > old ? ReorderTasks(moved, after: neighbour) : ReorderTasks(moved, before: neighbour))
    }

    /// Completes the subtask, or opens it again.
    public func setSubtaskCompleted(_ subtask: Task.ID, _ isCompleted: Bool) async {
        await run(MoveTask(task: subtask.uuidString, category: isCompleted ? .completed : .unstarted))
    }

    /// Makes the subtask a Task of its own.
    public func detachSubtask(_ subtask: Task.ID) async {
        await run(UpdateTasks([TaskUpdate(task: subtask.uuidString, clear: [.parent])]))
    }

    /// Takes the Task out of its parent.
    public func detach() async {
        await run(UpdateTasks([TaskUpdate(task: reference, clear: [.parent])]))
    }
}
