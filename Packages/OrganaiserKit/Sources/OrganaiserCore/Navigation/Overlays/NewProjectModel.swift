import Observation

/// The dialog for a new Project without any UI: its name and its Project key, which is suggested from the name until
/// the user writes one.
@MainActor
@Observable
public final class NewProjectModel {
    public var name = "" {
        didSet {
            if name != oldValue { problem = nil }
        }
    }
    /// What the user wrote as the key; nil until then.
    private var ownKey: String?
    /// The Project keys that are taken, also by Projects in Trash.
    private var usedKeys: Set<String>
    /// Why the last try to create it failed.
    private var problem: String?
    @ObservationIgnored private unowned let actions: TaskActionsModel
    @ObservationIgnored private var isCreating = false

    init(actions: TaskActionsModel) {
        self.actions = actions
        usedKeys = Set(actions.tracker.projects.map(\.key))
        actions.enqueue { [weak self] in
            let keys = try? await actions.tracker.commands.execute(ListProjectKeys(), as: .user)
            if let self, let keys { usedKeys = Set(keys) }
        }
    }

    public var key: String {
        get { ownKey ?? ProjectKeySuggestion.key(for: name, avoiding: usedKeys) }
        set {
            guard newValue != key else { return }  // A field that begins editing sets what it shows.
            ownKey = newValue.uppercased()
            problem = nil
        }
    }

    public var hasProblem: Bool { problem != nil || usedKeys.contains(key.trimmed) }

    /// What the keys of its Tasks will look like, or why it cannot be created.
    public var note: String {
        if let problem { return problem }
        let key = key.trimmed
        return usedKeys.contains(key) ? "\(key) is already used" : "Tasks will be named \(key.isEmpty ? "KEY" : key)-1"
    }

    /// Creates the Project and shows it. Nothing happens while the name or the key is empty.
    public func create() {
        guard !name.trimmed.isEmpty, !key.trimmed.isEmpty, !usedKeys.contains(key.trimmed), !isCreating else { return }
        isCreating = true
        let command = CreateProject(name: name, key: key)
        actions.enqueue { [self] in
            do throws(CommandError) {
                let project = try await actions.tracker.commands.execute(command, as: .user)
                await actions.showCreated(project)
            } catch {
                problem = error.message(forOne: true)
            }
            isCreating = false
        }
    }
}

extension TaskActionsModel {
    /// Shows a Project that was just created: its Tasks to someone in the Tracker, else its Notes.
    fileprivate func showCreated(_ project: Project) async {
        newProject = nil
        await tracker.refresh()
        if navigator.selectedArea == .tracker {
            tracker.open(.project(project.id))
            navigator.showStart(of: .tracker)
        } else {
            navigator.noteProject = project.id
            navigator.showStart(of: .notes)
        }
        let entry = await latestEntry { entry in
            entry.commandName == CreateProject.name && entry.changes.contains { $0.after?.project?.id == project.id }
        }
        showToast("Project created", undoing: entry)
    }
}

/// The keys of every Project, also of those in Trash: a new Project cannot take them.
///
/// Not in `CommandCatalog`: an Agent sees the keys in `list_projects`.
struct ListProjectKeys: Query {
    static let name = "list_project_keys"

    func execute(in context: inout CommandContext) -> [String] {
        context.state.projects.values.map(\.key).sorted()
    }
}
