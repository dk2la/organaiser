import Observation

/// State of the Tracker's Task search. Runs the `SearchTasks` query; the Tracker shows the
/// results instead of the open view while the search text is not blank.
@MainActor
@Observable
public final class TaskSearchModel {
    private let commands: CommandLayer

    public var text = ""
    public private(set) var results: [TaskSearchResult] = []
    public private(set) var errorMessage: String?

    public init(commands: CommandLayer) {
        self.commands = commands
    }

    /// Whether there is anything to search for (the results then take the place of the view).
    public var isSearching: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func search() async {
        guard isSearching else {
            results = []
            errorMessage = nil
            return
        }
        do {
            results = try await commands.execute(SearchTasks(text: text), as: .user)
            errorMessage = nil
        } catch {
            results = []
            errorMessage = error.localizedDescription
        }
    }

    /// Searches again whenever the Tracker data changes, including changes synced from another device.
    public func followUpdates() async {
        for await _ in await commands.updates() {
            await search()
        }
    }
}
