import Foundation
import Observation

/// All labels, the shared ones and those of each Project: to rename, recolor, move and delete them, and to make new
/// ones. Mac and iPhone show the same model.
@MainActor
@Observable
public final class LabelListModel: CommandRunning {
    /// The labels of one Project, or the shared ones.
    public struct Group: Hashable, Sendable, Identifiable {
        /// nil for the shared labels.
        public var project: Project?
        public var labels: [TaskLabel]

        public var id: Project.ID? { project?.id }
    }

    public private(set) var projects: [Project] = []
    private var labels: [TaskLabel] = []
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

    @ObservationIgnored let commands: CommandLayer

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
            if !projects.contains(where: { $0.id == newProjectID }) { newProjectID = nil }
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
        guard canAdd else { return }
        let project = projects.first { $0.id == newProjectID }
        // Those it can stand beside on a Task: a shared one meets the labels of every Project.
        let color = LabelColor.leastUsed(in: labels.filter { label in
            project == nil || label.projectID == nil || label.projectID == project?.id
        })
        if await change(CreateLabel(name: newName, color: color, projectKey: project?.key)) { newName = "" }
    }

    /// Returns whether the label has that name now; an empty one changes nothing.
    @discardableResult
    public func rename(_ label: TaskLabel, to name: String) async -> Bool {
        let name = name.trimmed
        guard !name.isEmpty, name != label.name else { return false }
        return await change(EditLabel(label: label.id.uuidString, name: name))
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
    private func change(_ command: some Command) async -> Bool {
        guard await run(command) else { return false }
        // Undo takes back the last change, so only the deletion that was the last one can be undone here.
        deleted = nil
        return true
    }
}
