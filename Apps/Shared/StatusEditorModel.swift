import Foundation
import Observation
import OrganaiserCore

/// State of the Statuses editor. A thin wrapper: every change goes through the command layer.
@MainActor
@Observable
final class StatusEditorModel {
    private let commands: CommandLayer

    private(set) var statuses: [Status] = []
    var newStatusName = ""
    /// The last command error (e.g. a duplicate name or deleting Backlog), shown above the list.
    var errorMessage: String?

    init(commands: CommandLayer) {
        self.commands = commands
    }

    func refresh() async {
        do {
            statuses = try await commands.execute(ListStatuses(), as: .user)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createStatus() async {
        if await run(CreateStatus(name: newStatusName)) { newStatusName = "" }
    }

    func rename(_ status: Status, to name: String) async {
        guard name != status.name else { return }
        await run(RenameStatus(statusID: status.id, name: name))
    }

    /// Moves a Status one place up (`offset` -1) or down (+1).
    func move(_ status: Status, by offset: Int) async {
        guard let index = statuses.firstIndex(of: status) else { return }
        await run(MoveStatus(statusID: status.id, position: index + offset))
    }

    func delete(_ status: Status) async {
        await run(DeleteStatus(statusID: status.id))
    }

    /// Whether `status` can move one place by `offset`: Backlog stays first, Done stays last.
    func canMove(_ status: Status, by offset: Int) -> Bool {
        guard status.role == nil, let index = statuses.firstIndex(of: status) else { return false }
        let target = index + offset
        return target >= 1 && target <= statuses.count - 2
    }

    @discardableResult
    private func run<C: Command>(_ command: C) async -> Bool {
        defer { _Concurrency.Task { await refresh() } }
        do {
            _ = try await commands.execute(command, as: .user)
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
}
