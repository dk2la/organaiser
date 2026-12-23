extension TaskFields {
    /// Sets the estimate of `task`, which is in its new Project already. Clearing also removes one that does not show.
    func applyEstimate(
        to task: inout Task, clearing: Set<ClearableTaskField>, in state: TrackerState
    ) throws(CommandError) {
        let points = try clearing.value(of: .estimate, given: estimate, current: nil)
        if clearing.contains(.estimate) { task.estimate = nil }
        guard let points else { return }
        guard let project = task.projectID.flatMap({ state.projects[$0] }) else {
            throw .validation(field: "estimate", message: """
                Only Tasks of a Project that uses estimates can have one: give a projectKey too.
                """)
        }
        guard let settings = project.estimateSettings else {
            throw .validation(field: "estimate", message: """
                Project \(project.key) does not use estimates. set_project_settings switches them on.
                """)
        }
        // The value the Task has is fine, also when the scale changed since.
        guard points == task.estimate || settings.values.contains(where: { $0.points == points }) else {
            let values = settings.values.map { value in
                value.name == String(value.points) ? value.name : "\(value.points) (\(value.name))"
            }
            throw .validation(field: "estimate", message: """
                \(points) is not on the scale of Project \(project.key). Use one of: \(values.joined(separator: ", ")).
                """)
        }
        task.estimate = points
    }
}
