import Foundation
import Observation

/// State of the Statuses screen, which shows the set of one Project or of the Tasks without a Project.
/// A thin wrapper: every change goes through the command layer.
@MainActor
@Observable
public final class StatusEditorModel {
    private let commands: CommandLayer

    public private(set) var projects: [Project] = []
    /// The Project whose Statuses are shown; nil for the Tasks without a Project.
    public var projectID: Project.ID?
    public private(set) var statuses: [Status] = []
    public var newStatusName = ""
    public var newStatusCategory = StatusCategory.started
    /// The last command error (e.g. a duplicate name or deleting the only Status of a category), shown above the list.
    public var errorMessage: String?

    public init(commands: CommandLayer, projectID: Project.ID?) {
        self.commands = commands
        self.projectID = projectID
    }

    private var projectKey: String? { projects.first { $0.id == projectID }?.key }

    public func refresh() async {
        do {
            projects = try await commands.execute(ListProjects(), as: .user)
            if projectKey == nil { projectID = nil }  // The Project is gone.
            let shown = projectID
            let statuses = try await commands.execute(ListStatuses(projectKey: projectKey), as: .user)
            if projectID == shown { self.statuses = statuses }  // Else another Project was chosen meanwhile.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Refreshes whenever the Tracker data changes, until the calling task is cancelled.
    public func follow() async {
        let updates = await commands.updates()
        await refresh()
        for await _ in updates { await refresh() }
    }

    public func createStatus() async {
        let command = CreateStatus(name: newStatusName, category: newStatusCategory, projectKey: projectKey)
        if await run(command) { newStatusName = "" }
    }

    public func rename(_ status: Status, to name: String) async {
        guard name != status.name else { return }
        await run(RenameStatus(statusID: status.id, name: name))
    }

    public func setCategory(of status: Status, to category: StatusCategory) async {
        await run(SetStatusCategory(statusID: status.id, category: category))
    }

    /// The Statuses of one category in order.
    public func statuses(in category: StatusCategory) -> [Status] {
        statuses.filter { $0.category == category }
    }

    /// Moves a Status one place up (`offset` -1) or down (+1) within its category.
    public func move(_ status: Status, by offset: Int) async {
        guard let index = statuses(in: status.category).firstIndex(of: status) else { return }
        await run(MoveStatus(statusID: status.id, position: index + offset))
    }

    public func delete(_ status: Status) async {
        await run(DeleteStatus(statusID: status.id))
    }

    /// Whether `status` can move one place by `offset` within its category.
    public func canMove(_ status: Status, by offset: Int) -> Bool {
        let siblings = statuses(in: status.category)
        guard let index = siblings.firstIndex(of: status) else { return false }
        return siblings.indices.contains(index + offset)
    }

    /// Whether `status` can be deleted or change its category: every category keeps at least one Status.
    public func canLeaveCategory(_ status: Status) -> Bool {
        statuses(in: status.category).count > 1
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
