import Foundation
import Observation

/// State of the Statuses screen, which shows the set of one Project or of the Tasks without a Project.
/// A thin wrapper: every change goes through the command layer.
@MainActor
@Observable
public final class StatusEditorModel: SavesTypedTexts {
    public let commands: CommandLayer

    public private(set) var projects: [Project] = []
    /// The Project whose Statuses are shown; nil for the Tasks without a Project.
    public var projectID: Project.ID?
    public private(set) var statuses: [Status] = []
    /// The names as they stand in their fields.
    public var names = TextDrafts<Status.ID>()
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
            guard projectID == shown else { return }  // Another Project was chosen meanwhile.
            self.statuses = statuses
            names.receive(statuses.map { ($0.id, $0.name) })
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

    /// Adds the Status in `newStatusName`. A refused name stays there.
    public func createStatus() async {
        guard let command = creation else { return }
        let name = newStatusName
        newStatusName = ""  // At once: Return, leaving the field and closing the page can all ask for it.
        if await !run(command), newStatusName.isEmpty { newStatusName = name }
    }

    private var creation: CreateStatus? {
        newStatusName.trimmed.isEmpty
            ? nil : CreateStatus(name: newStatusName, category: newStatusCategory, projectKey: projectKey)
    }

    /// Saves the name in the field of a Status. An empty one goes back to the stored one; a refused one stays.
    public func saveName(of status: Status.ID) async {
        guard let (name, before) = names.startSaving(status) else { return }
        let succeeded = await run(RenameStatus(statusID: status, name: name))
        names.endSaving(status, succeeded: succeeded, before: before)
    }

    public var unsavedCommands: [any Command] {
        let edits: [any Command] = statuses.compactMap { status in
            names.change(of: status.id).map { RenameStatus(statusID: status.id, name: $0) }
        }
        return edits + (creation.map { [$0] } ?? [])
    }

    public func saveChangedTexts() async {
        for status in statuses { await saveName(of: status.id) }
    }

    public func saveTexts() async {
        await saveChangedTexts()
        await createStatus()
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
