extension ActivityEntry {
    /// E.g. `Linked pull request #12 “Fix the login” to Task T-1`; nil when the change is about something
    /// else.
    func gitHubSummary(of change: RecordChange) -> String? {
        if let words = change.repositoryWords { return words }
        if (change.after ?? change.before)?.gitHubIssue != nil { return issueSummary(of: change) }
        if let rule = (change.after ?? change.before)?.statusRule {
            return "\(change.after == nil ? "Removed" : change.before == nil ? "Set" : "Changed") \(rule.readableName)"
        }
        guard let link = (change.after ?? change.before)?.gitHubLink, let words = change.gitHubWords else { return nil }
        // Beside the move of the Task it says why.
        if commandName == ApplyStatusRules.name { return words.lowercasedFirstLetter }
        guard let key = key(of: link.taskID) else { return words }
        return switch (change.before, change.after) {
        case (nil, _): "\(words) to Task \(key)"
        case (_, nil): "\(words) from Task \(key)"
        default: "\(words) (Task \(key))"
        }
    }
}

extension RecordChange {
    /// What happened to a connected repository; nil for any other record.
    fileprivate var repositoryWords: String? {
        guard let repository = (after ?? before)?.repository else { return nil }
        if let words = issueSyncWords { return words }
        let name = "“\(repository.repository)”"
        guard let before = before?.repository, let after = after?.repository else {
            return "\(after == nil ? "Disconnected" : "Connected") the repository \(name)"
        }
        if onlyNotesRepositoryID { return "Read the repository \(name) for the first time" }
        let isOn = after.commitsSince != nil
        return (before.commitsSince != nil) != isOn
            ? "Switched \(isOn ? "on" : "off") linking the commits of \(name)" : "Changed the repository \(name)"
    }

    /// What happened to a GitHub link, from its Task's point of view; nil for any other record.
    var gitHubWords: String? {
        switch (before?.gitHubLink, after?.gitHubLink) {
        case (nil, nil): nil
        case (nil, let link?): "Linked \(link.name)"
        case (let link?, nil): "Removed the link to \(link.name)"
        case (let earlier?, let link?): Self.words(from: earlier, to: link)
        }
    }

    private static func words(from earlier: GitHubLink, to link: GitHubLink) -> String {
        // What a Status rule was applied for is told beside the move of the Task.
        let previous = earlier.state != link.state ? earlier.state : earlier.appliedState
        guard previous != link.state, earlier.state != link.state || earlier.appliedState != link.appliedState,
              let state = link.state.known else { return "Updated \(link.name)" }
        if link.kind.known == .commit {
            let what = state == .merged ? "reached the default branch" : "was pushed"
            return "\(link.name.capitalizedFirstLetter) \(what)"
        }
        let what = switch state {
        case .draft: "became a draft"
        case .open: previous?.known == .closed ? "was reopened" : "was opened"
        case .reviewRequested: "waits for a review"
        case .readyForMerge: "is ready for merge"
        case .merged: "was merged"
        case .closed: "was closed"
        }
        return "\(link.name.capitalizedFirstLetter) \(what)"
    }
}
