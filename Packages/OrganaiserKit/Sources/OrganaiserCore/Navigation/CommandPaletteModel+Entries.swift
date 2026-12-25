/// What the command palette shows.
extension CommandPaletteModel {
    /// What to show, best first; without a text everything but the Tasks.
    public var sections: [Section] {
        guard isOpen else { return [] }
        if let step {
            let entries = step.content.entries.map {
                Entry(
                    id: $0.id, target: .value($0.choice), title: $0.name, detail: $0.detail,
                    isCurrent: $0.isCurrent)
            }
            return Self.filled([Section(id: "values", entries: entries)])
        }
        if let pickList {
            let options = MenuSearch(text).matches(pickList.options, name: \.title) { $0.detail.map { [$0] } ?? [] }
            return Self.filled([Section(id: "options", entries: options.map {
                Entry(
                    id: "option:\($0.id)", target: .option($0.id), title: $0.title, detail: $0.detail,
                    isCurrent: $0.isCurrent, systemImage: $0.systemImage)
            })])
        }
        let search = MenuSearch(found.text)
        return Self.filled(search.isEmpty ? commands + places : matches(search))
    }

    private static func filled(_ sections: [Section]) -> [Section] { sections.filter { !$0.entries.isEmpty } }

    /// The actions for what is highlighted here: Tasks, or what the screen of another Area shows.
    private var itemActions: [AppAction] {
        hasSubject ? actions.taskActions().flatMap(\.self) : actions.shownScreen?.itemActions ?? []
    }

    /// What the actions for Tasks or for the items of the screen are for.
    private var itemsTitle: String {
        guard hasSubject else { return actions.shownScreen?.itemsTitle ?? "" }
        let isSelection = actions.subject == .selection && actions.selection.selectedCount > 1
        return isSelection ? actions.subjectName ?? "" : "This Task"
    }

    private var commands: [Section] {
        [section(itemsTitle, id: "items", of: itemActions),
         section(actions.shownScreen?.area.title, id: "screen", of: actions.shownScreen?.screenActions ?? [])]
            + [ActionGroup.create, .goTo, .savedView, .general, .select].map { group in
                section(group.title, id: group.title, of: group.actions.filter(actions.offers))
            }
    }

    private func section(_ title: String?, id: String, of actions: [AppAction]) -> Section {
        Section(id: id, title: title, entries: actions.map(entry))
    }

    /// The groups with the actions that match.
    private func matchingCommands(_ search: MenuSearch) -> [Section] {
        var sections = commands.map { section in
            var section = section
            // The key of an action, such as S, finds it first. Otherwise an action is meant only when a word of it
            // begins with the text; what the user wrote is looked for in full.
            let withKey = section.entries.filter { hasKey($0, search) }
            section.entries = withKey + search.matches(
                section.entries.filter { !withKey.contains($0) }, insideWords: false, name: \.title,
                others: { $0.action?.otherWords ?? [] })
            return section
        }
        let meantByKey = sections.firstIndex { $0.entries.first.map { hasKey($0, search) } == true }
        if let meantByKey { sections.insert(sections.remove(at: meantByKey), at: 0) }
        return sections
    }

    /// Whether the text is the key that runs this action where the user is.
    private func hasKey(_ entry: Entry, _ search: MenuSearch) -> Bool {
        entry.action?.singleKeys(in: actions.keyPlace).contains(where: search.isExactly) == true
    }

    private func matches(_ search: MenuSearch) -> [Section] {
        [Section(id: "key", title: "Task key", entries: found.tasks.withKey.map { [Self.entry($0)] } ?? [])]
            + matchingCommands(search) + [
            Section(id: "notes", title: "Notes", entries: found.notes.map { note in
                Entry(
                    id: "note:\(note.id)", target: .note(note), title: note.title,
                    detail: tracker.projects.first { $0.id == note.projectID }?.key)
            }),
            Section(id: "tasks", title: "Tasks", entries: found.tasks.others.map(Self.entry)),
            Section(id: "events", title: "Events", entries: found.events.map(entry))
        ] + [settings(search)] + places.map { section in
            var section = section
            section.entries = search.matches(section.entries, name: \.title) { $0.detail.map { [$0] } ?? [] }
            return section
        }
    }

    /// The pages of the settings, once the user looks for one.
    private func settings(_ search: MenuSearch) -> Section {
        let pages = search.matches(SettingsPage.allCases, insideWords: false, name: \.title, others: \.otherWords)
        return Section(id: "settings", title: "Settings", entries: pages.map {
            Entry(id: "settings:\($0)", target: .settings($0), title: $0.title)
        })
    }

    /// The Projects, the epics that are not over and the views. Today is an action, with its keys.
    private var places: [Section] {
        [
            Section(id: "projects", title: "Projects", entries: tracker.projects.map {
                Entry(
                    id: "project:\($0.id)", target: .view(.project($0.id)), title: $0.name, detail: $0.key)
            }),
            Section(id: "epics", title: "Epics", entries: tracker.epics.filter { !$0.state.isClosed }.map { epic in
                Entry(
                    id: "epic:\(epic.id)", target: .epic(epic.id), title: epic.name,
                    detail: tracker.projects.first { $0.id == epic.projectID }?.key)
            }),
            Section(id: "sprints", title: "Sprints", entries: tracker.projects.flatMap { project in
                tracker.sprints(of: project.id).map {
                    Entry(
                        id: "sprint:\($0.id)", target: .view(.sprint($0.number, project: project.id)), title: $0.name,
                        detail: "\(project.name), \($0.dates(in: tracker.commands.locale))", sprintPhase: $0.phase)
                }
            }),
            Section(id: "views", title: "Views", entries: [
                Entry(id: "view:all", target: .view(.allTasks), title: "All Tasks"),
                Entry(id: "view:none", target: .view(.withoutProject), title: "No Project")
            ] + tracker.savedViews.map {
                Entry(id: "view:\($0.id)", target: .view(.saved($0.id)), title: $0.name)
            })
        ]
    }

    private func entry(_ action: AppAction) -> Entry {
        Entry(
            id: "action:\(action)", target: .action(action), title: actions.title(of: action),
            keys: action.readableKeys(in: actions.keyPlace))
    }

    /// The Task key, and the Status of a Task that is closed.
    private static func entry(_ found: TaskSearchResult) -> Entry {
        let key = found.task.key.description
        return Entry(
            id: "task:\(found.id)", target: .task(found), title: found.task.title,
            detail: found.status.category.isClosed ? "\(key) · \(found.status.name)" : key)
    }

    private func entry(_ event: Event) -> Entry {
        let day = Day(containing: event.start, in: tracker.commands.timeZone)
        return Entry(
            id: "event:\(event.id)", target: .event(event), title: event.title,
            detail: day.monthAndDay(in: tracker.commands.locale))
    }

    /// The Statuses among the values: the icon of a Started one depends on the others.
    public var statuses: [Status] { step?.content.statuses ?? [] }

    /// The Saved views, for their icons.
    public var savedViews: [SavedView] { tracker.savedViews }
}

private extension AppAction {
    /// The keys to show beside the action where the user is: a single key that works here, else the main shortcut.
    func readableKeys(in place: ShortcutPlace) -> String? {
        let single = shortcuts.first { shortcut in
            shortcut.places.contains(place) && shortcut.keys.second == nil
                && !shortcut.keys.first.modifiers.contains(.command)
        }
        return (single ?? shortcuts.first)?.keys.description
    }

    /// The characters that run the action there when pressed alone.
    func singleKeys(in place: ShortcutPlace) -> [String] {
        shortcuts.compactMap { shortcut in
            guard shortcut.places.contains(place), shortcut.keys.second == nil, shortcut.keys.first.modifiers.isEmpty,
                  case .character(let character) = shortcut.keys.first.key else { return nil }
            return String(character)
        }
    }
}
