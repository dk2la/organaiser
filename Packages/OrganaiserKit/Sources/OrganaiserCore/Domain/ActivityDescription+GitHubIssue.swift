extension ActivityEntry {
    /// E.g. `Issue #12 “Fix the login” was closed on GitHub (Task T-1)`; nil when the changes of its Task tell it.
    func issueSummary(of change: RecordChange) -> String? {
        guard let issue = (change.after ?? change.before)?.gitHubIssue, change.before != nil, change.after != nil
        else { return nil }
        let isTold = changes.contains { other in
            guard let record = other.after ?? other.before else { return false }
            return record.task?.id == issue.taskID || record.comment?.taskID == issue.taskID
        }
        guard !isTold else { return nil }
        let words = change.gitHubIssueWords ?? "Updated \(issue.name)"
        return key(of: issue.taskID).map { "\(words) (Task \($0))" } ?? words
    }
}

extension RecordChange {
    /// What happened to the issue that a Task follows, from the Task's point of view; nil when the changes of the Task
    /// tell it, and for any other record.
    var gitHubIssueWords: String? {
        guard let issue = after?.gitHubIssue else { return nil }
        guard let earlier = before?.gitHubIssue else { return "Follows \(issue.name) on GitHub" }
        guard earlier.state != issue.state, let state = issue.state.known else { return nil }
        let what = switch state {
        case .open: "reopened"
        case .completed: "closed as completed"
        case .notPlanned: "closed as not planned"
        }
        return "\(issue.name.capitalizedFirstLetter) was \(what) on GitHub"
    }

    /// What changed about the issues of a connected repository; nil when nothing did.
    var issueSyncWords: String? {
        guard let earlier = before?.repository, let repository = after?.repository,
              earlier.issuesSince != repository.issuesSince
                || earlier.includesOlderIssues != repository.includesOlderIssues
        else { return nil }
        let name = "“\(repository.repository)”"
        guard repository.issuesSince != nil else { return "Issues of \(name) no longer become Tasks" }
        return repository.includesOlderIssues == true
            ? "New and open issues of \(name) become Tasks" : "New issues of \(name) become Tasks"
    }
}
