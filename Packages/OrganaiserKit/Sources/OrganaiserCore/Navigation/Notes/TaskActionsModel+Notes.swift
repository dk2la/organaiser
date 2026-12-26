extension TaskActionsModel {
    /// The Note whose page the user sees.
    public var shownNote: Note.ID? {
        if case .note(let id)? = navigator.path.last { return id }
        guard navigator.selectedArea == .notes, navigator.path.isEmpty else { return nil }
        return (screen as? NoteActions)?.notes.page?.noteID
    }

    /// Whether the app listens, in its window or over other apps.
    public var isDictating: Bool { quickEntry.isListening || dictationPanel.isListening }
}
