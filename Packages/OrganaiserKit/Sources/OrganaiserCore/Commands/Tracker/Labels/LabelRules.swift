import Foundation

/// Descriptions the label commands share.
enum LabelArguments {
    static let label = "The label: its name (any case) or its id, as list_labels returns it."
    static let projectKey = """
        When label is a name: the Project key (any case) of the Project whose label it is; omit for a shared label.
        """
}

extension TrackerState {
    /// `name` trimmed, or a validation error when it is empty or another label of the scope already has it.
    /// `excluding` is the label being renamed.
    func validLabelName(
        _ name: String, in projectID: Project.ID?, excluding: TaskLabel.ID? = nil
    ) throws(CommandError) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw .validation(field: "name", message: "A label needs a name.") }
        let taken = labels(forTasksIn: projectID).first {
            $0.projectID == projectID && $0.id != excluding && $0.hasName(name)
        }
        guard let taken else { return name }
        let project = projectID.flatMap { projects[$0]?.key }
        throw .validation(
            field: "name",
            message: project.map { "There is already a label named “\(taken.name)” in Project \($0)." }
                ?? "There is already a shared label named “\(taken.name)”.")
    }

    /// The label a command changes: by id, or by name among those of the Project (nil: the shared ones).
    /// The labels of a Project in Trash cannot be changed.
    func labelToChange(_ reference: String, projectKey: String?) throws(CommandError) -> TaskLabel {
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        let project = try projectKey.map { key throws(CommandError) in try requireProject(withKey: key) }
        let own = labels(forTasksIn: project?.id).filter { $0.projectID == project?.id }
        if let named = own.first(where: { $0.hasName(reference) }) { return named }
        guard let label = UUID(uuidString: reference).flatMap({ self.label($0) }) else {
            let scope = project.map { " in Project \($0.key)" } ?? ""
            throw .validation(field: "label", message: """
                There is no \(project == nil ? "shared " : "")label “\(reference)”\(scope).\(Self.list(own))\
                \(project == nil ? " Give projectKey for a label of a Project." : "")
                """)
        }
        if let project = trashedProject(label.projectID) { throw .inTrash("Project \(project.key) “\(project.name)”") }
        return label
    }

    /// The label for a Task of the Project (nil: without one), by name or id, or an error on `field`.
    func label(
        _ reference: String, forTasksIn projectID: Project.ID?, field: String
    ) throws(CommandError) -> TaskLabel {
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        if let named = label(named: reference, forTasksIn: projectID) { return named }
        guard let label = UUID(uuidString: reference).flatMap({ self.label($0) }) else {
            let owner = projectID.flatMap { projects[$0]?.key }.map { "of Project \($0)" } ?? "without a Project"
            throw .validation(field: field, message: """
                There is no label “\(reference)” for Tasks \(owner).\(Self.list(labels(forTasksIn: projectID))) \
                create_label adds one.
                """)
        }
        guard let owner = label.projectID, owner != projectID else { return label }
        throw .validation(field: field, message: """
            “\(label.name)” is a label of Project \(projects[owner]?.key ?? ""), so only its Tasks can have it.
            """)
    }

    private static func list(_ labels: [TaskLabel]) -> String {
        labels.isEmpty ? "" : " The labels are " + labels.map { "“\($0.name)”" }.joined(separator: ", ") + "."
    }
}

extension TaskFields {
    /// Sets the labels of `task`, which is in its new Project already.
    func applyLabels(
        to task: inout Task, clearing: Set<ClearableTaskField>, in state: TrackerState
    ) throws(CommandError) {
        let clears = clearing.contains(.labels)
        if clears, labels != nil {
            throw .validation(field: "labels", message: "Give labels or clear them, not both.")
        }
        guard addLabels != nil || removeLabels != nil else {
            if clears { task.setLabels([]) }
            if let labels { task.setLabels(try Self.ids(of: labels, "labels", for: task, in: state)) }
            return
        }
        guard labels == nil, !clears else {
            throw .validation(field: "labels", message: "Give labels, or addLabels and removeLabels, not both.")
        }
        let added = try Self.ids(of: addLabels ?? [], "addLabels", for: task, in: state)
        let shown = Set(state.labels(of: task).map(\.id))
        var removed: Set<TaskLabel.ID> = []
        for reference in removeLabels ?? [] {
            let ids = try state.labelIDs(toRemoveFor: reference)
            guard ids.isDisjoint(with: added) else {
                throw .validation(field: "removeLabels", message: "“\(reference)” is both added and removed.")
            }
            removed.formUnion(ids)
        }
        // One the Task shows already stays as it is, also under the id of a label merged into it.
        task.setLabels(state.labelIDs(of: task, without: removed).union(added.subtracting(shown)))
    }

    private static func ids(
        of references: [String], _ field: String, for task: Task, in state: TrackerState
    ) throws(CommandError) -> Set<TaskLabel.ID> {
        var ids: Set<TaskLabel.ID> = []
        for reference in references {
            ids.insert(try state.label(reference, forTasksIn: task.projectID, field: field).id)
        }
        return ids
    }
}

private extension TrackerState {
    /// The labels that `reference` can mean on some Task: a name stands for that label in every Project. An id may be
    /// of a label that is gone.
    func labelIDs(toRemoveFor reference: String) throws(CommandError) -> Set<TaskLabel.ID> {
        let reference = reference.trimmingCharacters(in: .whitespacesAndNewlines)
        let named = labels.values.filter { $0.mergedInto == nil && $0.hasName(reference) }
        if !named.isEmpty { return Set(named.map(\.id)) }
        guard let id = UUID(uuidString: reference) else {
            throw .validation(field: "removeLabels", message: "There is no label “\(reference)”.")
        }
        return [id, label(id)?.id ?? id]
    }
}
