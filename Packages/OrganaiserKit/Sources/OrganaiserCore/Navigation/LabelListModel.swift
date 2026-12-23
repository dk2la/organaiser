import Foundation
import Observation

/// All labels, the shared ones and those of each Project: to rename, recolor, move and delete them, and to make new
/// ones. Mac and iPhone show the same model.
@MainActor
@Observable
public final class LabelListModel: SavesTypedTexts, CommandRunning {
    /// The labels of one Project, or the shared ones.
    public struct Group: Hashable, Sendable, Identifiable {
        /// nil for the shared labels.
        public var project: Project?
        public var labels: [TaskLabel]

        public var id: Project.ID? { project?.id }
    }

    public private(set) var projects: [Project] = []
    private var labels: [TaskLabel] = []
    /// The names as they stand in their fields.
    public var names = TextDrafts<TaskLabel.ID>()
    /// The name of the label being added.
    public var newName = "" {
        didSet { if newName != oldValue { errorMessage = nil } }
    }
    /// The Project the new label is for; nil for all Tasks.
    public var newProjectID: Project.ID?
    /// The label deleted last, while it can be brought back.
    public private(set) var deleted: TaskLabel?
    /// Why the last change was not made, in user-facing English.
    public var errorMessage: String?

    @ObservationIgnored public let commands: CommandLayer

    /// - Parameter projectID: the Project the user comes from, for which a new label is made.
    public init(commands: CommandLayer, projectID: Project.ID? = nil) {
        self.commands = commands
        newProjectID = projectID
    }

    /// Shows the labels and keeps them up to date until the calling task is canceled.
    public func follow() async {
        await commands.follow { await refresh() }
    }

    public func refresh() async {
        do {
            projects = try await commands.execute(ListProjects(), as: .user)
            labels = try await commands.execute(ListLabels(), as: .user)
            names.receive(labels.map { ($0.id, $0.name) })
            if newProjectID != nil, !projects.contains(where: { $0.id == newProjectID }) {
                // A Project that is gone takes along what was typed for it, which must not become a shared label.
                newName = ""
                newProjectID = nil
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// The shared labels first, then the Projects that have labels, in their order.
    public var groups: [Group] {
        ([nil] + projects.map { $0 }).map { project in
            Group(project: project, labels: labels.filter { $0.projectID == project?.id })
        }
        .filter { !$0.labels.isEmpty }
    }

    // MARK: Changing

    public var canAdd: Bool { !newName.trimmed.isEmpty }

    /// Makes the label in `newName`, in a color that few others have, and empties the field for the next one.
    public func add() async {
        guard let command = creation else { return }
        let name = newName
        newName = ""  // At once: Return and closing the page can both ask for it.
        if await !change(command), newName.isEmpty {
            let message = errorMessage
            newName = name
            errorMessage = message
        }
    }

    private var creation: CreateLabel? {
        guard canAdd else { return nil }
        let project = projects.first { $0.id == newProjectID }
        // Those it can stand beside on a Task: a shared one meets the labels of every Project.
        let color = LabelColor.leastUsed(in: labels.filter { label in
            project == nil || label.projectID == nil || label.projectID == project?.id
        })
        return CreateLabel(name: newName, color: color, projectKey: project?.key)
    }

    /// Saves the name in the field of a label. An empty one goes back to the stored one, and so does one that is
    /// taken; the message says why.
    public func saveName(of label: TaskLabel.ID, leavingApp: Bool = false) async {
        guard let saving = names.startSaving(label, leavingApp: leavingApp) else { return }
        let succeeded = await change(EditLabel(label: label.uuidString, name: saving.text), quietly: leavingApp)
        names.endSaving(label, saving, succeeded: succeeded, takesBack: !leavingApp)
    }

    public var unsavedCommands: [any Command] {
        let edits: [any Command] = labels.compactMap { label in
            names.change(of: label.id).map { EditLabel(label: label.id.uuidString, name: $0) }
        }
        return edits + (creation.map { [$0] } ?? [])
    }

    public func saveChangedTexts() async {
        for label in labels { await saveName(of: label.id, leavingApp: true) }
    }

    public func saveTexts() async {
        for label in labels { await saveName(of: label.id) }
        await add()
    }

    public func recolor(_ label: TaskLabel, _ color: LabelColor) async {
        guard color != label.color else { return }
        await change(EditLabel(label: label.id.uuidString, color: color))
    }

    /// Makes the label one of `project`, or with nil a shared one.
    public func move(_ label: TaskLabel, to project: Project?) async {
        guard label.projectID != project?.id else { return }
        await change(EditLabel(
            label: label.id.uuidString, newProjectKey: project?.key, makesShared: project == nil ? true : nil))
    }

    /// Deletes the label and takes it off its Tasks. `undoDelete()` brings both back.
    public func delete(_ label: TaskLabel) async {
        if await change(DeleteLabel(label: label.id.uuidString)) { deleted = label }
    }

    public func undoDelete() async {
        guard deleted != nil else { return }
        await change(UndoLastChange())
    }

    @discardableResult
    private func change(_ command: some Command, quietly: Bool = false) async -> Bool {
        guard await run(command, quietly: quietly) else { return false }
        // Undo takes back the last change, so only the deletion that was the last one can be undone here.
        deleted = nil
        return true
    }
}
