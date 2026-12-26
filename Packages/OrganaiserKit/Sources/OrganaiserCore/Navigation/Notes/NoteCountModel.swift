import Observation

/// How many Notes there are, for the sidebar.
@MainActor
@Observable
public final class NoteCountModel {
    /// nil until it is known.
    public private(set) var count: Int?
    private let commands: CommandLayer

    public init(commands: CommandLayer) {
        self.commands = commands
    }

    /// Counts again whenever the Tracker data changes.
    public func follow() async {
        await commands.follow(ignoring: .besideNotes) { [weak self, commands] in
            if let count = try? await commands.execute(CountNotes(), as: .user) { self?.count = count }
        }
    }
}
