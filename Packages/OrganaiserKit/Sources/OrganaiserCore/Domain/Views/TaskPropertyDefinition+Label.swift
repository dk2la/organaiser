extension TaskPropertyDefinition {
    /// A Task can have several labels: it is then in the group of each.
    static var label: TaskPropertyDefinition {
        TaskPropertyDefinition(name: "Label", nameOfNone: "No label", values: .options(
            isList: true,
            own: { task, context in context.state.labels(of: task).map(\.id.uuidString) },
            all: { context in
                let merged = Dictionary(grouping: context.state.labels.values.filter { $0.mergedInto != nil }) {
                    context.state.label($0.id)?.id
                }
                return context.labels.map { label in
                    var option = PropertyOption(
                        id: label.id.uuidString, name: label.name, detail: label.projectID.map(context.nameOfSet),
                        icon: .label(label.color),
                        implied: label.projectID.map { [.project: [$0.uuidString]] } ?? [:])
                    option.otherIDs = merged[label.id]?.map(\.id.uuidString) ?? []
                    return option
                }
            }))
    }
}
