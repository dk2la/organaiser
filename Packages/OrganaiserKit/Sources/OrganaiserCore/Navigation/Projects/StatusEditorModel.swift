import Foundation
import Observation

/// State of the Statuses screen, which shows the set of one Project or of the Tasks without a Project.
/// A thin wrapper: every change goes through the command layer.
@MainActor
@Observable
public final class StatusEditorModel: SavesTypedTexts, CommandRunning {
    public let commands: CommandLayer

    public private(set) var projects: [Project] = []
    /// The Project whose Statuses are shown; nil for the Tasks without a Project.
    public var projectID: Project.ID?
    public private(set) var statuses: [Status] = []
    /// The names as they stand in their fields.
    public var names = TextDrafts<Status.ID>()
    public var newStatusName = "" {
        didSet { if oldValue.isEmpty { newStatusProjectID = projectID } }
    }
    /// The Project the new Status was typed for, which stays its Project when another one is shown.
    @ObservationIgnored private var newStatusProjectID: Project.ID?
    public var newStatusCategory = StatusCategory.started
    /// The last command error (e.g. a duplicate name or deleting the only Status of a category), shown above the list.
    public var errorMessage: String?

    public init(commands: CommandLayer, projectID: Project.ID?) {
        self.commands = commands
        self.projectID = projectID
    }

    private var projectKey: String? { key(of: projectID) }

    private func key(of project: Project.ID?) -> String? { projects.first { $0.id == project }?.key }

    public func refresh() async {
        do {
            projects = try await commands.execute(ListProjects(), as: .user)
            // A Project that is gone takes along what was typed for it.
            if newStatusProjectID != nil, key(of: newStatusProjectID) == nil { newStatusName = "" }
            if projectKey == nil { projectID = nil }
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
        await commands.follow { await refresh() }
    }

    /// Adds the Status in `newStatusName`. A refused name stays there.
    public func createStatus() async {
        guard let command = creation else { return }
        let (name, project) = (newStatusName, newStatusProjectID)
        newStatusName = ""  // At once: Return, leaving the field and closing the page can all ask for it.
        if await !run(command), newStatusName.isEmpty {
            newStatusName = name
            newStatusProjectID = project
        }
    }

    private var creation: CreateStatus? {
        guard !newStatusName.trimmed.isEmpty else { return nil }
        let key = key(of: newStatusProjectID)
        guard key != nil || newStatusProjectID == nil else { return nil }  // Not one for the Tasks without a Project.
        return CreateStatus(name: newStatusName, category: newStatusCategory, projectKey: key)
    }

    /// Saves the name in the field of a Status. An empty one goes back to the stored one; a refused one stays.
    public func saveName(of status: Status.ID, leavingApp: Bool = false) async {
        guard let saving = names.startSaving(status, leavingApp: leavingApp) else { return }
        let succeeded = await run(RenameStatus(statusID: status, name: saving.text), quietly: leavingApp)
        names.endSaving(status, saving, succeeded: succeeded)
    }

    public var unsavedCommands: [any Command] {
        let edits: [any Command] = statuses.compactMap { status in
            names.change(of: status.id).map { RenameStatus(statusID: status.id, name: $0) }
        }
        return edits + (creation.map { [$0] } ?? [])
    }

    public func saveChangedTexts() async {
        for status in statuses { await saveName(of: status.id, leavingApp: true) }
    }

    public func saveTexts() async {
        for status in statuses { await saveName(of: status.id) }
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
}
