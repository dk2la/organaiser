import Foundation
import Observation
import OrganaiserCore

/// State of the Trash screen. A thin wrapper: listing, restoring and deleting go through the command layer.
@MainActor
@Observable
final class TrashModel {
    private let commands: CommandLayer

    private(set) var entries: [TrashEntry] = []
    /// The last command error, shown above the list.
    var errorMessage: String?

    init(commands: CommandLayer) {
        self.commands = commands
    }

    func refresh() async {
        do {
            entries = try await commands.execute(ListTrash(), as: .user)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Re-queries whenever the Tracker data changes, including changes synced from another device.
    func followUpdates() async {
        for await _ in await commands.updates() {
            await refresh()
        }
    }

    func restore(_ entry: TrashEntry) async {
        await run(RestoreFromTrash(item: entry.id))
    }

    func deletePermanently(_ entry: TrashEntry) async {
        await run(DeleteFromTrash(item: entry.id))
    }

    func emptyTrash() async {
        await run(EmptyTrash())
    }

    private func run(_ command: some Command) async {
        do {
            _ = try await commands.execute(command, as: .user)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }
}
