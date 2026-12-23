/// `⌘Z` in the Tracker: undoes the user's own last change of a Task, a Project, a Status, a label, a Comment, a
/// Relation or a Saved view made on this device, or the removal of a draft, the way `UndoChange` undoes it. Running it
/// again goes one change further back.
///
/// It never undoes what an Agent or an automatic rule did, or what the user did on another device: those are
/// undone from the Activity log. When the last change can no longer be undone, the error names it and says why,
/// and that change is passed over: the next run goes on with the one before it.
///
/// Not in `CommandCatalog`: an Agent undoes a change it names, with `undo_change`.
public struct UndoLastChange: Command {
    public static let name = "undo_last_change"

    public init() {}

    /// The change that was undone.
    @discardableResult
    public func execute(in context: inout CommandContext) async throws(CommandError) -> ActivityEntry {
        guard context.actor == .user else {
            throw .cannotUndo("Only the user can undo their last change. Undo a change you name with undo_change.")
        }
        guard let last = context.ownChanges.popLast() else {
            throw .cannotUndo("There is no Tracker change of yours on this device left to undo.")
        }
        guard let entry = context.state.activityLog.last(where: { $0.id == last }) else {
            return try await execute(in: &context)  // No longer in the Activity log.
        }
        do {
            try await UndoChange(entryID: last).execute(in: &context)
        } catch .cannotUndo(let reason) {
            throw .cannotUndo("Last change: \(entry.summary). \(reason)")
        } catch {
            context.ownChanges.append(last)  // It may work the next time, e.g. once calendar access is given.
            throw error
        }
        return entry
    }
}
