extension TrackerRecord {
    /// How the record is named in the Activity log; nil for records the user never sees.
    var readableName: String? {
        switch self {
        case .status(let status): "Status “\(status.name)”"
        case .task(let task): "Task \(task.key) “\(task.title)”"
        case .project(let project): "Project \(project.key) “\(project.name)”"
        case .note(let note): "Note “\(note.title)”"
        case .label(let label): "Label “\(label.name)”"
        case .epic(let epic): "Epic “\(epic.name)”"
        case .milestone(let milestone): "Milestone “\(milestone.name)”"
        case .capture(let capture): capture.readableName
        case .comment(let comment): "Comment “\(comment.excerpt)”"
        case .savedView(let view): "Saved view “\(view.name)”"
        case .taskDraft(let draft): "draft “\(draft.name)”"
        case .sprintResult(let result): Sprint.name(result.number)
        // How they are told is in `ActivityDescription+GitHub`.
        case .gitHubLink, .gitHubLinkRemoval, .gitHubIssue, .repository, .statusRule: nil
        case .sprintPlan, .taskKeyCounter, .activityEntry, .connectedAgent, .relation: nil
        }
    }
}
