import Foundation

extension ActivityEntry {
    /// `Changed the sprint settings of Project ORG` or `Ended Sprint 3 of Project ORG: 5 Tasks completed, 2 moved to
    /// Sprint 4`; nil for another change.
    func sprintSummary(of change: RecordChange) -> String? {
        if let result = change.after?.sprintResult, change.before == nil { return endSummary(of: result) }
        guard change.after?.sprintPlan != nil || change.before?.sprintPlan != nil else { return nil }
        let command = try? JSONDecoder().decode(SetUpSprints.self, from: Data(arguments.utf8))
        let owner = command.map { " of Project \($0.projectKey.trimmed.uppercased())" } ?? ""
        return switch (change.before?.sprintPlan?.isOn ?? false, change.after?.sprintPlan?.isOn ?? false) {
        case (false, true): "Switched on the sprints\(owner)"
        case (true, false): "Switched off the sprints\(owner)"
        default: "Changed the sprint settings\(owner)"
        }
    }

    private func endSummary(of result: SprintResult) -> String {
        let command = try? JSONDecoder().decode(SprintRollover.self, from: Data(arguments.utf8))
        let owner = command.map { " of Project \($0.projectKey)" } ?? ""
        let counts = Dictionary(grouping: result.tasks, by: \.outcome.known).mapValues(\.count)
        let parts = [
            (SprintOutcome.completed, "completed"), (.canceled, "canceled"),
            (.rolledOver, "moved to \(Sprint.name(result.number + 1))"), (.left, "left it for Backlog")
        ].compactMap { outcome, text in counts[outcome].map { (count: $0, text: text) } }
        guard let first = parts.first else { return "Ended \(Sprint.name(result.number))\(owner)" }
        let texts = ["\(first.count) Task\(first.count == 1 ? "" : "s") \(first.text)"]
            + parts.dropFirst().map { "\($0.count) \($0.text)" }
        return "Ended \(Sprint.name(result.number))\(owner): \(texts.joined(separator: ", "))"
    }
}

extension SprintResult {
    /// What the end of the sprint did to the Task, for its timeline; nil when it was finished in it.
    func text(for task: Task.ID) -> String? {
        switch tasks.first(where: { $0.id == task })?.outcome.known {
        case .rolledOver: "Moved from \(Sprint.name(number)) to \(Sprint.name(number + 1))"
        case .left: "Left \(Sprint.name(number)), which ended"
        case .completed, .canceled, nil: nil
        }
    }
}
