import Observation

/// State of the list of drafts.
@MainActor
@Observable
public final class DraftListModel {
    private let commands: CommandLayer

    /// The one changed last first.
    public private(set) var drafts: [SavedDraft] = []
    public private(set) var errorMessage: String?

    public init(commands: CommandLayer) {
        self.commands = commands
    }

    public func refresh() async {
        do {
            drafts = try await commands.execute(ListDrafts(), as: .user)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func delete(_ draft: SavedDraft.ID) async {
        do {
            try await commands.execute(DeleteDraft(draft: draft), as: .user)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    /// Loads again whenever the Tracker data changes, including changes synced from another device.
    public func followUpdates() async {
        // A draft can be of a Task that comes from a Note.
        for await _ in await commands.updates(ignoring: Set.besideTasks.subtracting([.taskDraft, .note])) {
            await refresh()
        }
    }
}
