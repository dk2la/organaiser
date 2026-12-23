extension TaskPropertyDefinition {
    /// The ids are points. A view of Projects that call the same points differently shows the number, with the T-shirt
    /// size next to it.
    static var estimate: TaskPropertyDefinition {
        TaskPropertyDefinition(
            name: "Estimate", nameOfNone: "No estimate", isGroupable: false,
            isUsed: { !$0.estimateSettings.isEmpty },
            // Also what no Project here offers now, so a stored filter keeps working whatever the settings are.
            lookUp: LookUp(hint: "Give points or a T-shirt size, e.g. 3 or M.") { value, _ in
                (Int(value).flatMap { $0 < 0 ? nil : $0 } ?? EstimateScale.points(ofSize: value)).map(String.init)
            },
            isOwnName: true,
            values: .options(
                own: { task, context in context.state.estimate(of: task).map { [String($0.points)] } ?? [] },
                all: options(in:)))
    }

    /// The values of the scales in the view, and others that its Tasks have.
    private static func options(in context: ViewContext) -> [PropertyOption] {
        let settings = context.estimateSettings
        guard !settings.isEmpty else { return [] }
        let sets = Set(context.sets)
        let points = context.state.tasks.values.lazy.filter { !$0.isInTrash && sets.contains($0.projectID) }
            .compactMap { context.state.estimate(of: $0)?.points }
        return Set(points).union(settings.flatMap(\.values).map(\.points)).sorted().map { points in
            let number = String(points)
            let names = Set(settings.map { $0.value(of: points).name })
            guard names.count > 1 else { return PropertyOption(id: number, name: names.first ?? number) }
            return PropertyOption(
                id: number, name: number, detail: names.subtracting([number]).sorted().joined(separator: ", "))
        }
    }
}

private extension ViewContext {
    /// How the Projects of the view that use estimates count them.
    var estimateSettings: [EstimateSettings] { projects.compactMap(\.estimateSettings) }
}
