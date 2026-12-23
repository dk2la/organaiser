import Foundation

extension TaskPropertyDefinition {
    /// The values are the Tasks that have subtasks in the view, in Manual order, whether the view shows them or not.
    static var parent: TaskPropertyDefinition {
        TaskPropertyDefinition(
            name: "Parent", nameOfNone: "No parent", visibility: .hidden,
            lookUp: TaskPropertyDefinition.LookUp(hint: "Give a Task key or a Task id.") { reference, context in
                try? context.state.task(referencedBy: reference).id.uuidString
            },
            // Of the parent, and of its subtasks: each can be of another Project.
            projects: { ids, context in
                let parents = ids.compactMap(UUID.init(uuidString:)).compactMap { context.state.tasks[$0] }
                guard !parents.isEmpty else { return nil }
                let subtasks = parents.flatMap { context.tree.subtasks(of: $0.id) }
                    .compactMap { context.state.tasks[$0] }
                return Set((parents + subtasks).map { $0.projectID?.uuidString ?? "" })
            },
            values: .options(
                own: { task, context in context.tree.parent(of: task.id).map { [$0.uuidString] } ?? [] },
                all: { context in
                    let sets = Set(context.sets)
                    let parents = Set(context.state.tasks.values.lazy.filter { sets.contains($0.projectID) }
                        .compactMap { context.tree.parent(of: $0.id) })
                    return parents.compactMap { context.state.tasks[$0] }
                        .map { (task: $0, order: ManualOrder(of: $0)) }.sorted { $0.order < $1.order }
                        .map { parent, _ in
                            var option = PropertyOption(
                                id: parent.id.uuidString, name: parent.title, key: parent.key.description,
                                detail: parent.key.description)
                            option.isShownEmpty = false
                            return option
                        }
                }))
    }
}
