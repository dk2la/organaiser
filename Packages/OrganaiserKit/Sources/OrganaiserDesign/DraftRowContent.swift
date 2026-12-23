import Foundation
import OrganaiserCore

/// What a row of the list of drafts shows. Plain data, so it can be tested without rendering.
public struct DraftRowContent: Hashable, Sendable {
    public var title: String
    /// The Project key; nil without a Project.
    public var projectKey: String?
    /// The first line of the description, then the number of subtasks; nil without both.
    public var detail: String?
    /// What the draft lost because it is gone or belongs to another Project; nil when it is as it was saved.
    public var leftOut: String?
    public var changedAt: Date

    public init(_ draft: SavedDraft) {
        title = draft.task.title.isEmpty ? "Untitled" : draft.task.title
        projectKey = draft.task.fields.projectKey
        let text = draft.task.fields.description?.split(whereSeparator: \.isNewline).first.map(String.init)
        let subtasks = draft.task.subtasks?.count ?? 0
        let parts = [text, subtasks == 0 ? nil : subtasks == 1 ? "1 subtask" : "\(subtasks) subtasks"]
            .compactMap { $0 }
        detail = parts.isEmpty ? nil : parts.joined(separator: " · ")
        leftOut = draft.leftOut.isEmpty ? nil : "Left out: \(draft.leftOut.joined(separator: ", "))"
        changedAt = draft.updatedAt
    }
}
