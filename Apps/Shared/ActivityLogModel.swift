import Foundation
import Observation
import OrganaiserCore

/// State of the Activity log screen. A thin wrapper: listing and undo go through the command layer.
@MainActor
@Observable
final class ActivityLogModel {
    private let commands: CommandLayer

    private(set) var entries: [ActivityEntry] = []
    /// Which Actor's changes to show; `nil` shows all.
    var actorFilter: ActorFilter? {
        didSet { _Concurrency.Task { await refresh() } }
    }
    /// The last command error (e.g. an undo that is no longer possible), shown above the list.
    var errorMessage: String?

    init(commands: CommandLayer) {
        self.commands = commands
    }

    func refresh() async {
        do {
            entries = try await commands.execute(ListActivityLog(actor: actorFilter), as: .user)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Re-lists the entries whenever the Tracker data changes: a command here, an Agent's change or
    /// changes synced from another device. Runs until the calling task is cancelled.
    func followUpdates() async {
        for await _ in await commands.updates() {
            await refresh()
        }
    }

    func undo(_ entry: ActivityEntry) async {
        do {
            try await commands.execute(UndoChange(entryID: entry.id), as: .user)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }
}

extension Actor {
    /// The Actor as the Activity log shows it.
    var displayName: String {
        switch self {
        case .user: "You"
        case .agent(let name?): "Agent (\(name))"
        case .agent(nil): "Agent"
        }
    }

    var systemImage: String {
        switch self {
        case .user: "person"
        case .agent: "sparkles"
        }
    }
}
