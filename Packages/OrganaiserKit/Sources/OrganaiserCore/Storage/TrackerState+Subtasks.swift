import Foundation

/// Subtasks and their parents.
///
/// A Task holds the id of its parent, and what that means is worked out when it is read: while the parent is not here
/// (not synced yet, or deleted for good) or in Trash, the Task shows without one, and it is a subtask again once the
/// parent is back.
extension TrackerState {
    // MARK: Reading

    /// The Task's parent, unless it is not here or in Trash.
    func parent(of task: Task) -> Task? {
        guard let parent = task.parentID.flatMap({ tasks[$0] }), !parent.isInTrash, !isTopOfLoop(task)
        else { return nil }
        return parent
    }

    /// The subtasks of the Task that are not in Trash, in Manual order. Not their own subtasks.
    func subtasks(of id: Task.ID) -> [Task] {
        tasks.values.filter { $0.parentID == id && !$0.isInTrash && !isTopOfLoop($0) }
            .sorted { ManualOrder(of: $0) < ManualOrder(of: $1) }
    }

    /// How others name `task`; nil while its Status is not here.
    func summary(of task: Task) -> TaskSummary? {
        status(of: task).map { TaskSummary(id: task.id, key: task.key, title: task.title, status: $0) }
    }

    /// How much of these Tasks, such as subtasks or those of an epic, is done; nil when none counts.
    func progress(of tasks: some Sequence<Task>) -> TaskProgress? {
        TaskProgress(of: tasks.lazy.compactMap { task in
            status(of: task).map {
                TaskProgress.CountedTask(
                    category: $0.category, amount: amount(of: task), isEstimated: estimateSettings(for: task) != nil)
            }
        })
    }

    /// `task` with the references to show only, for results: its labels, epic, milestone, estimate, sprint and
    /// parent.
    func withVisibleReferences(_ task: Task, sprints: SprintIndex) -> Task {
        withVisibleReferences(task, sprints: sprints) { parent(of: $0)?.id }
    }

    /// The same for many Tasks, with a quicker way to find the parent of one.
    func withVisibleReferences(_ task: Task, sprints: SprintIndex, parent: (Task) -> Task.ID?) -> Task {
        var task = sprints.withVisibleSprint(withVisibleEstimate(withVisibleEpic(withVisibleLabels(task))))
        if task.parentID != nil {
            let parent = parent(task)
            if parent != task.parentID { task.parentID = parent }
        }
        return task
    }

    // MARK: Loops

    /// Whether `task` is a subtask of `ancestor`, directly or through others. Tasks in Trash count: they can come back.
    func isSubtask(_ task: Task.ID, of ancestor: Task.ID) -> Bool {
        var seen: Set<Task.ID> = [task]
        var current = tasks[task]?.parentID
        while let id = current, seen.insert(id).inserted {
            if id == ancestor { return true }
            current = tasks[id]?.parentID
        }
        return false
    }

    /// Commands refuse loops, but two devices that are offline can make one together. The Task of the loop that was
    /// created first then counts as its top: it has no parent. That depends on the Tasks only, so all devices agree.
    private func isTopOfLoop(_ task: Task) -> Bool {
        var loop: [Task] = []
        var seen: Set<Task.ID> = []
        var current: Task? = task
        while let next = current, seen.insert(next.id).inserted {
            loop.append(next)
            current = next.parentID.flatMap { tasks[$0] }
        }
        return current?.id == task.id && Self.top(of: loop)?.id == task.id
    }

    private static func top(of loop: [Task]) -> Task? {
        loop.min { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
    }

    /// Takes the parent off the top of every loop, so that it does not close again when another Task of it is
    /// detached. Returns the changed records.
    mutating func openSubtaskLoops() -> [TrackerRecord] {
        subtaskLoops.compactMap(\.first).map { top in
            var top = top
            top.parentID = nil
            tasks[top.id] = top
            return .task(top)
        }
    }

    /// The Tasks of every loop, its top first.
    var subtaskLoops: [[Task]] {
        var loops: [[Task]] = []
        var seen: Set<Task.ID> = []
        for task in tasks.values where task.parentID != nil && !seen.contains(task.id) {
            var path: [Task] = []
            var current: Task? = task
            while let next = current, seen.insert(next.id).inserted {
                path.append(next)
                current = next.parentID.flatMap { tasks[$0] }
            }
            // Ends at a Task seen before; in a loop when that was on this very path.
            guard let end = current, let start = path.firstIndex(where: { $0.id == end.id }) else { continue }
            let loop = path[start...]
            guard let top = Self.top(of: Array(loop)) else { continue }
            loops.append([top] + loop.filter { $0.id != top.id })
        }
        return loops
    }
}

/// The parents and subtasks of all Tasks that are not in Trash, worked out once: looking through the Tasks for each
/// of them would be slow.
struct TaskTree {
    private var parents: [Task.ID: Task.ID] = [:]
    private var children: [Task.ID: [Task.ID]] = [:]

    init(_ state: TrackerState) {
        let tops = Set(state.subtaskLoops.compactMap(\.first?.id))
        for task in state.tasks.values where !task.isInTrash {
            guard let parent = task.parentID, state.tasks[parent]?.isInTrash == false, !tops.contains(task.id)
            else { continue }
            parents[task.id] = parent
            children[parent, default: []].append(task.id)
        }
    }

    func parent(of task: Task.ID) -> Task.ID? { parents[task] }

    /// In no particular order.
    func subtasks(of task: Task.ID) -> [Task.ID] { children[task] ?? [] }

    /// The subtasks at every depth, without `excluded` and what is below them, in no particular order. There are no
    /// loops here, so this ends.
    func allSubtasks(of task: Task.ID, besides excluded: Set<Task.ID> = []) -> [Task.ID] {
        var result: [Task.ID] = []
        var next = subtasks(of: task)
        while let id = next.popLast() {
            guard !excluded.contains(id) else { continue }
            result.append(id)
            next += subtasks(of: id)
        }
        return result
    }
}
