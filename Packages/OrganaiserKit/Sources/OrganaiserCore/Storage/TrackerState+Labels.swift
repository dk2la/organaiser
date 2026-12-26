import Foundation

/// The labels of Tasks.
///
/// A Task holds ids, and what an id stands for is worked out when it is read. So a Task can arrive before its
/// labels, deleting a label changes that one record (undo gives it back to every Task, also to those changed since),
/// and no device rewrites Tasks because of labels, which could overwrite newer changes to them.
extension TrackerState {
    // MARK: Reading

    /// The label with this id, or the one it was merged into; nil when it is not here.
    func label(_ id: TaskLabel.ID) -> TaskLabel? { labels.resolved(id) }

    /// The labels to show for `task`, in order.
    func labels(of task: Task) -> [TaskLabel] {
        guard let ids = task.labelIDs else { return [] }
        return Self.ordered(Set(ids.compactMap { visibleLabel($0, in: task.projectID) }), projects: projects)
    }

    /// `task` with the ids of the labels to show only, for results.
    func withVisibleLabels(_ task: Task) -> Task {
        guard let ids = task.labelIDs else { return task }
        let visible = ids.map { visibleLabel($0, in: task.projectID)?.id }
        // Nearly always they are the ones the Task has.
        let isInOrder = zip(ids, ids.dropFirst()).allSatisfy { $0.uuidString < $1.uuidString }
        if isInOrder, visible == ids { return task }
        var task = task
        task.setLabels(Set(visible.compactMap(\.self)))
        return task
    }

    /// The labels that Tasks of the Project (nil: without one) can have, in order: the shared ones and its own.
    func labels(forTasksIn projectID: Project.ID?) -> [TaskLabel] {
        labels(ofProjects: projectID.map { [$0] } ?? [])
    }

    /// The shared labels and those of the Projects, in order.
    func labels(ofProjects projectIDs: Set<Project.ID>) -> [TaskLabel] {
        let found = labels.values.filter { label in
            label.mergedInto == nil && label.projectID.map(projectIDs.contains) ?? true
        }
        return Self.ordered(found, projects: projects)
    }

    /// What Tasks of the Project (nil: without one) call `name`: the Project's own label, otherwise the shared one.
    func label(named name: String, forTasksIn projectID: Project.ID?) -> TaskLabel? {
        let named = labels(forTasksIn: projectID).filter { $0.name.isSameName(as: name) }
        return named.first { $0.projectID != nil } ?? named.first
    }

    /// The label a Task of the Project has for `id`. While data is still arriving it can be one of another Project:
    /// then it is the one with the same name here.
    private func visibleLabel(_ id: TaskLabel.ID, in projectID: Project.ID?) -> TaskLabel? {
        label(id).flatMap { counterpart(of: $0, forTasksIn: projectID) }
    }

    private func counterpart(of label: TaskLabel, forTasksIn projectID: Project.ID?) -> TaskLabel? {
        guard let owner = label.projectID, owner != projectID else { return label }
        return self.label(named: label.name, forTasksIn: projectID)
    }

    /// By name; of those with the same name the shared one first, then by the name of the Project.
    private static func ordered(
        _ labels: some Sequence<TaskLabel>, projects: [Project.ID: Project]
    ) -> [TaskLabel] {
        labels.map { label in
            (label, label.name.localizedLowercase, label.projectID.map { projects[$0]?.name.localizedLowercase ?? "" })
        }.sorted { lhs, rhs in
            (lhs.1, lhs.2 == nil ? 0 : 1, lhs.2 ?? "", lhs.0.id.uuidString)
                < (rhs.1, rhs.2 == nil ? 0 : 1, rhs.2 ?? "", rhs.0.id.uuidString)
        }.map(\.0)
    }

    // MARK: Changing the labels of a Task

    /// The labels of `task` once it is in another Project: those of its old Project are swapped for the ones with
    /// the same name there, or dropped. An id whose label is not here stays: whose label it is is not known.
    func labelIDs(of task: Task, movedTo projectID: Project.ID?) -> Set<TaskLabel.ID> {
        Set((task.labelIDs ?? []).compactMap { id in
            guard let label = label(id) else { return id }
            return counterpart(of: label, forTasksIn: projectID)?.id
        })
    }

    /// The labels among `references` (names or ids) that Tasks of the Project can have, those of another Project
    /// swapped as when a Task moves. The rest is left out.
    func labelIDs(_ references: [String], forTasksIn projectID: Project.ID?) -> [TaskLabel.ID] {
        references.compactMap { reference in
            label(named: reference, forTasksIn: projectID)?.id
                ?? UUID(uuidString: reference).flatMap { visibleLabel($0, in: projectID)?.id }
        }
    }

    /// The ids `task` has without those that stand for one of `removed`.
    func labelIDs(of task: Task, without removed: Set<TaskLabel.ID>) -> Set<TaskLabel.ID> {
        Set(task.labelIDs ?? []).filter { id in
            !removed.contains(id) && !(visibleLabel(id, in: task.projectID).map { removed.contains($0.id) } ?? false)
        }
    }

    // MARK: Two devices

    /// The labels that are not merged, by what has to be unique, the earliest first.
    var labelsByName: [LabelScope: [TaskLabel]] {
        Dictionary(grouping: labels.values.filter { $0.mergedInto == nil }) {
            LabelScope(projectID: $0.projectID, name: $0.name.lowercased())
        }.mapValues { $0.sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) } }
    }

    /// Two labels with the same name in the same scope (each device made one offline) become one: the earlier
    /// (createdAt, then id) stays as it is and takes over the later. The rule is deterministic, so all devices
    /// agree. The later record stays and points to the earlier, for Tasks that got its id on a device that did not
    /// know yet. Returns the changed records.
    mutating func mergeLabelsWithTheSameName() -> [TrackerRecord] {
        var changed: [TrackerRecord] = []
        for group in labelsByName.values {
            for var label in group.dropFirst() {
                label.mergedInto = group[0].id
                labels[label.id] = label
                changed.append(.label(label))
            }
        }
        return changed
    }
}

extension [TaskLabel.ID: TaskLabel] {
    /// The label with this id, or the one it was merged into; nil when it is not here.
    func resolved(_ id: TaskLabel.ID) -> TaskLabel? {
        var found = self[id]
        // A label is only merged into an earlier one; the count is for data that breaks that.
        for _ in self {
            guard let next = found?.mergedInto else { break }
            found = self[next]
        }
        return found?.mergedInto == nil ? found : nil
    }
}

/// Where a label's name has to be unique: among the shared labels or those of one Project, in any case.
struct LabelScope: Hashable {
    var projectID: Project.ID?
    var name: String
}

extension Task {
    /// The ids are kept sorted, so the same labels are always the same value.
    mutating func setLabels(_ ids: Set<TaskLabel.ID>) {
        labelIDs = ids.isEmpty ? nil : ids.sorted { $0.uuidString < $1.uuidString }
    }
}
