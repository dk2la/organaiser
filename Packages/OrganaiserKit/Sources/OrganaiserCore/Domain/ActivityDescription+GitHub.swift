extension ActivityEntry {
    /// E.g. `Linked pull request #12 “Fix the login” to Task T-1`; nil when the change is about something
    /// else.
    func gitHubSummary(of change: RecordChange) -> String? {
        if let repository = (change.after ?? change.before)?.repository {
            if let words = change.issueSyncWords { return words }
            return "\(change.after == nil ? "Disconnected" : "Connected") the repository “\(repository.repository)”"
        }
        if (change.after ?? change.before)?.gitHubIssue != nil { return issueSummary(of: change) }
        guard let link = (change.after ?? change.before)?.gitHubLink, let words = change.gitHubWords else { return nil }
        guard let key = key(of: link.taskID) else { return words }
        return switch (change.before, change.after) {
        case (nil, _): "\(words) to Task \(key)"
        case (_, nil): "\(words) from Task \(key)"
        default: "\(words) (Task \(key))"
        }
    }
}

extension RecordChange {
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
        guard earlier.state != link.state, let state = link.state.known else { return "Updated \(link.name)" }
        let what = switch state {
        case .draft: "became a draft"
        case .open: earlier.state.known == .closed ? "was reopened" : "was opened"
        case .reviewRequested: "waits for a review"
        case .readyForMerge: "is ready for merge"
        case .merged: "was merged"
        case .closed: "was closed"
        }
        return "\(link.name.capitalizedFirstLetter) \(what)"
    }
}
