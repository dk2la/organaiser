import Foundation
import Observation

/// The settings of one Project, without any UI. Each change goes through the command layer and applies at once, so
/// there is nothing to save, except the Project key, which gives every Task a new key and is changed on request.
///
/// A section of the settings screen shows `project` and changes it with `change(_:)`, or with `run(_:)` for a command
/// of its own.
@MainActor
@Observable
public final class ProjectSettingsModel {
    public let commands: CommandLayer
    /// The Project is kept by id, so it stays open when its Project key changes.
    public let projectID: Project.ID

    /// Nil until it is loaded, and when it is gone.
    public private(set) var project: Project?
    /// Whether the Project no longer exists or is in Trash.
    public private(set) var isGone = false
    /// The name and the Project key as they stand in their fields.
    public var name = ""
    public var key = ""
    /// The last command error, shown until the next change or until the user closes it.
    public var errorMessage: String?

    public init(commands: CommandLayer, projectID: Project.ID) {
        self.commands = commands
        self.projectID = projectID
    }

    public func refresh() async {
        do {
            let new = try await commands.execute(ListProjects(), as: .user).first { $0.id == projectID }
            isGone = new == nil
            guard new != project else { return }
            // A field the user is typing in keeps its text.
            if name == project?.name ?? "" { name = new?.name ?? "" }
            if key == project?.key ?? "" { key = new?.key ?? "" }
            project = new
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

    /// Saves the name when its field is left. An empty one is taken back.
    public func saveName() async {
        guard let project, name != project.name else { return }
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !new.isEmpty, new != project.name {
            guard await run(RenameProject(projectKey: project.key, name: new)) else { return }
        }
        name = self.project?.name ?? ""
    }

    /// Whether the key field holds something else than the Project key.
    public var canChangeKey: Bool {
        let typed = key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return project != nil && !typed.isEmpty && typed != project?.key
    }

    /// Gives the Project the key in the field; its Tasks get new keys and keep the old ones as aliases.
    public func changeKey() async {
        guard canChangeKey, let project else { return }
        if await run(ChangeProjectKey(projectKey: project.key, newKey: key)), let new = self.project?.key { key = new }
    }

    /// Changes one or more settings of the Project.
    public func change(_ set: (inout SetProjectSettings) -> Void) async {
        guard let project else { return }
        var command = SetProjectSettings(projectKey: project.key)
        set(&command)
        await run(command)
    }

    /// Moves the Project with its Tasks and Notes to Trash. Returns whether it succeeded.
    public func moveToTrash() async -> Bool {
        guard let project else { return false }
        return await run(DeleteProject(projectKey: project.key))
    }

    /// Runs `command` as the user, shows its error if it fails, and loads the Project again. Returns whether it
    /// succeeded.
    @discardableResult
    public func run(_ command: some Command) async -> Bool {
        var succeeded = false
        do {
            _ = try await commands.execute(command, as: .user)
            errorMessage = nil
            succeeded = true
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
        return succeeded
    }
}
