extension TaskPropertyDefinition {
    /// The pull requests linked to a Task, by their state. One that waits for a review or is ready for merge is
    /// open too.
    static var link: TaskPropertyDefinition {
        TaskPropertyDefinition(
            name: "Pull request", nameOfNone: "No pull request", isGroupable: false, visibility: .never,
            isUsed: { !$0.linkStates.isEmpty || !$0.state.repositories.isEmpty },
            values: .options(
                isList: true,
                own: { task, context in (context.linkStates[task.id] ?? []).map(\.rawValue) },
                all: { _ in GitHubLink.State.allCases.map { PropertyOption(value: $0.rawValue, name: $0.name) } }))
    }
}

extension TrackerState {
    /// The states of the pull requests of each Task, worked out once per query.
    var linkStates: [Task.ID: Set<GitHubLink.State>] {
        gitHubLinks.values.reduce(into: [:]) { states, link in
            // The commits of a branch stay open after a squash.
            guard link.kind.known == .pullRequest else { return }
            // A state only a later version knows still means that there is a link.
            guard !isRemoved(link) else { return }
            var own: Set<GitHubLink.State> = link.state.known.map { [$0] } ?? []
            if [.reviewRequested, .readyForMerge].contains(link.state.known) || own.isEmpty { own.insert(.open) }
            states[link.taskID, default: []].formUnion(own)
        }
    }
}
