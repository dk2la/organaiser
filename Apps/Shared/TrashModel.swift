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

extension TrashEntry {
    /// What the row says below the title, e.g. "Project ORG · 3 Tasks, 1 Note".
    var detailText: String {
        var parts = [key.map { "\(kind.name) \($0)" } ?? kind.name]
        if let projectKey, kind != .project { parts.append("in \(projectKey)") }
        if kind == .project {
            parts.append("with \(Self.count(taskCount, "Task")), \(Self.count(noteCount, "Note"))")
        }
        return parts.joined(separator: " · ")
    }

    var systemImage: String {
        switch kind {
        case .task: "checklist"
        case .note: "note.text"
        case .project: "folder"
        }
    }

    private static func count(_ number: Int, _ noun: String) -> String {
        "\(number) \(noun)\(number == 1 ? "" : "s")"
    }
}
