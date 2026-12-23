import Foundation
import Observation

/// The epics of one Project, without any UI: shared by Mac and iPhone. Every change goes through the command layer.
@MainActor
@Observable
public final class EpicListModel {
    public let commands: CommandLayer
    public let projectID: Project.ID

    /// Nil until it is loaded, and when it is gone.
    public private(set) var project: Project?
    /// Whether the Project no longer exists or is in Trash.
    public private(set) var isGone = false
    /// Every epic in the user's order, with its milestones and progress.
    public private(set) var epics: [EpicDetails] = []
    /// The name of the epic being added.
    public var newName = ""
    /// The last command error, shown until the next change or until the user closes it.
    public var errorMessage: String?

    public init(commands: CommandLayer, projectID: Project.ID) {
        self.commands = commands
        self.projectID = projectID
    }

    /// The epics that are not over, then the completed and canceled ones.
    public var openEpics: [EpicDetails] { epics.filter { !$0.epic.state.isClosed } }
    public var closedEpics: [EpicDetails] { epics.filter(\.epic.state.isClosed) }

    // MARK: Loading

    public func refresh() async {
        do {
            let project = try await commands.execute(ListProjects(), as: .user).first { $0.id == projectID }
            let epics = if let project {
                try await commands.execute(ListEpics(projectKey: project.key), as: .user)
            } else {
                [EpicDetails]()
            }
            (self.project, self.epics, isGone) = (project, epics, project == nil)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Refreshes whenever the Tracker data changes, also by sync, until the calling task is cancelled.
    public func follow() async {
        let updates = await commands.updates()
        await refresh()  // Whatever changed before the subscription.
        for await _ in updates { await refresh() }
    }

    // MARK: Changing

    /// Creates an epic with the name in the field, after the others, and returns it to open its page. A refused name
    /// stays in the field.
    @discardableResult
    public func create() async -> Epic.ID? {
        guard let project, !newName.trimmed.isEmpty else { return nil }
        var id: Epic.ID?
        do {
            id = try await commands.execute(CreateEpic(name: newName, projectKey: project.key), as: .user).id
            (newName, errorMessage) = ("", nil)
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
        return id
    }

    /// Whether there is an epic to change places with, `step` places further down among those shown with it.
    public func canMove(_ epic: Epic.ID, by step: Int) -> Bool { neighbor(of: epic, step) != nil }

    /// Moves an epic up (-1) or down (1) among those shown with it.
    public func move(_ epic: Epic.ID, by step: Int) async {
        guard let neighbor = neighbor(of: epic, step) else { return }
        await move(epic, toPlaceOf: neighbor)
    }

    /// A row dragged within `shown` (`openEpics` or `closedEpics`), as `onMove` of a list reports it.
    public func move(_ shown: [EpicDetails], from offsets: IndexSet, to offset: Int) async {
        guard let from = offsets.first, shown.indices.contains(from) else { return }
        let target = offset > from ? offset - 1 : offset
        guard target != from, shown.indices.contains(target) else { return }
        await move(shown[from].id, toPlaceOf: shown[target].id)
    }

    /// Deletes the epic with its milestones. Its Tasks stay.
    public func delete(_ epic: Epic.ID) async {
        await run(DeleteEpic(epic: epic.uuidString))
    }

    private func neighbor(of epic: Epic.ID, _ step: Int) -> Epic.ID? {
        let shown = [openEpics, closedEpics].first { $0.contains { $0.id == epic } } ?? []
        guard let index = shown.firstIndex(where: { $0.id == epic }) else { return nil }
        return shown.indices.contains(index + step) ? shown[index + step].id : nil
    }

    private func move(_ epic: Epic.ID, toPlaceOf other: Epic.ID) async {
        guard let position = epics.firstIndex(where: { $0.id == other }) else { return }
        await run(MoveEpic(epic: epic.uuidString, position: position))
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
