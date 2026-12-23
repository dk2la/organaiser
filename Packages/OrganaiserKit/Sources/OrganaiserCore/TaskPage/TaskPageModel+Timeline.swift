import Foundation

/// The Comments on the Task and the changes to it.
extension TaskPageModel {
    /// How the user writes dates.
    public var locale: Locale { commands.locale }

    /// The timeline as the page shows it. Empty while there is nothing to tell but that the user created the Task.
    public var timelineEntries: [TaskTimelineEntry] {
        if timeline.omitted == 0, timeline.items.count == 1, let only = timeline.items.first,
           only.kind == .change, only.actor == .user { return [] }
        return TaskTimelineEntry.entries(of: timeline, unfolded: unfoldedChanges)
    }

    /// How many earlier items are not loaded.
    public var earlierItemCount: Int { timeline.omitted }

    /// Shows the changes that are folded up in this entry.
    public func unfold(_ entry: TaskTimelineEntry.ID) { unfoldedChanges.insert(entry) }

    /// Loads more of what happened earlier.
    public func showEarlierItems() async {
        timelineLimit *= 2
        await refresh()
    }

    func receive(_ timeline: TaskTimeline) {
        self.timeline = timeline
        let comments = Dictionary(
            uniqueKeysWithValues: timeline.items.filter { $0.kind == .comment }.map { ($0.id, $0) })
        for (id, draft) in commentEdits {
            if let comment = comments[id] {
                commentEdits[id]?.receive(comment.text)
            } else if timeline.omitted == 0 {
                // Deleted elsewhere: what the user typed goes on as a new Comment.
                commentEdits[id] = nil
                if draft.hasChanges { newComment += (newComment.isEmpty ? "" : "\n\n") + draft.text }
            }
        }
        restoreComments(in: comments)
    }

    /// Takes up what was typed before the page was closed, once.
    private func restoreComments(in comments: [Comment.ID: TimelineItem]) {
        guard !hasRestoredComments else { return }
        let drafts = commentDrafts.load(of: taskID)
        if newComment.isEmpty { newComment = drafts.new }
        for (id, text) in drafts.edits {
            guard let comment = comments[id] else { continue }
            var draft = TextDraft(comment.text)
            draft.text = text
            commentEdits[id] = draft
        }
        if let text = drafts.newItem, newItem.isEmpty { newItem = text }
        if let text = drafts.newSubtask, newSubtask.isEmpty {
            newSubtask = text
            isAddingSubtask = true
        }
        keepsNewTexts = drafts.newItem != nil || drafts.newSubtask != nil
        hasRestoredComments = true
    }

    /// Keeps the unsent texts on this device.
    func keepUnsentTexts() {
        guard hasRestoredComments else { return }
        var drafts = CommentDrafts(new: newComment, edits: commentEdits.mapValues(\.text))
        if keepsNewTexts, !newItem.isEmpty { drafts.newItem = newItem }
        if keepsNewTexts, !newSubtask.isEmpty { drafts.newSubtask = newSubtask }
        commentDrafts.save(drafts, of: taskID)
    }

    // MARK: Writing

    public var canAddComment: Bool { !Self.trimmed(newComment).isEmpty }

    /// Sends `newComment` and empties the field.
    public func addComment() async {
        let text = newComment
        guard canAddComment else { return }
        newComment = ""
        await run(CreateComment(task: reference, text: text)) {
            if newComment.isEmpty { newComment = text }
        }
    }

    // MARK: Editing

    public func isEditing(_ comment: Comment.ID) -> Bool { commentEdits[comment] != nil }

    public func edit(_ comment: Comment.ID) {
        guard !isEditing(comment), let item = timeline.items.first(where: { $0.id == comment }) else { return }
        commentEdits[comment] = TextDraft(item.text)
    }

    /// What the field of a Comment being edited shows.
    public func text(ofComment comment: Comment.ID) -> String { commentEdits[comment]?.text ?? "" }

    public func setText(_ text: String, ofComment comment: Comment.ID) { commentEdits[comment]?.text = text }

    /// Whether the Comment was changed elsewhere while the user was editing it.
    public func isChangedElsewhere(_ comment: Comment.ID) -> Bool { commentEdits[comment]?.changedElsewhere ?? false }

    /// The field was left without saving: what was typed stays there as unsent text. Without a change editing ends.
    public func leaveEditing(_ comment: Comment.ID) {
        if commentEdits[comment]?.hasChanges == false { cancelEditing(comment) }
    }

    /// Ends editing and leaves the Comment as it is.
    public func cancelEditing(_ comment: Comment.ID) { commentEdits[comment] = nil }

    /// Whether there is a text to save.
    public func canSave(_ comment: Comment.ID) -> Bool { !Self.trimmed(text(ofComment: comment)).isEmpty }

    /// Saves the Comment being edited. It stays open when that fails.
    public func save(_ comment: Comment.ID) async {
        guard let draft = commentEdits[comment], canSave(comment) else { return }
        guard Self.trimmed(draft.text) != draft.stored else { return cancelEditing(comment) }
        if await run(EditComment(comment: comment, text: draft.text)) != nil { commentEdits[comment] = nil }
    }

    public func delete(_ comment: Comment.ID) async {
        let draft = commentEdits.removeValue(forKey: comment)
        await run(DeleteComment(comment: comment)) { commentEdits[comment] = draft }
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
