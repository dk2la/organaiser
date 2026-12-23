/// Saved views in the Tracker: which there are, saving the open view, and the changes to one that are not saved.
///
/// Unsaved changes stay on this device until the user saves or resets them, also when the view changes on another
/// device meanwhile: `savedViewChangedMeanwhile` then tells, saving replaces that version and resetting shows it.
/// When the view is deleted they wait, in case it comes back by undo.
extension TrackerModel {
    // MARK: Reading

    /// The Saved views in the sidebar, in order.
    public var pinnedViews: [SavedView] { savedViews.filter(\.isPinned) }

    /// The open view as it is saved; nil when the open view is not a Saved view.
    public var savedView: SavedView? {
        guard case .saved(let id) = view else { return nil }
        return savedView(id)
    }

    /// Whether to offer Save and Reset.
    public var hasUnsavedViewChanges: Bool { savedView.flatMap { unsavedChanges[$0.id] } != nil }

    /// Whether the settings of the open view were also changed elsewhere since the user changed them here.
    public var savedViewChangedMeanwhile: Bool {
        guard let savedView, let changes = unsavedChanges[savedView.id] else { return false }
        return !changes.base.isSame(as: savedView.settings)
    }

    /// The Projects the open view asks for that are in Trash or no longer exist.
    public var missingProjects: [MissingProject] { result?.missingProjects ?? [] }

    private func savedView(_ id: SavedView.ID) -> SavedView? { savedViews.first { $0.id == id } }

    // MARK: Saving the open view

    /// Saves what the open view shows as a new Saved view and opens that, at the same place. Without a name it is
    /// called like the open view. Changes to an open Saved view then belong to the new one only.
    /// - Returns: the new view; nil when it could not be saved.
    @discardableResult
    public func saveView(named name: String? = nil) async -> SavedView? {
        let source = place
        let command = CreateSavedView(
            name: name ?? Status.freeName(like: nameOfView, besides: savedViews.map(\.name)),
            settings: options.wholeSettings)
        guard let created = await output(of: command) else { return nil }
        if case .saved(let id) = source.view { discardChanges(to: id) }
        guard view == source.view else { return created }  // The user went on to another view.
        copyPlace(source, to: .saved(created.id))
        open(.saved(created.id))
        await refresh()
        return created
    }

    /// Saves the changes to the open Saved view.
    public func saveViewChanges() async {
        guard case .saved(let id) = view, let changes = unsavedChanges[id] else { return }
        let options = options
        let edit = EditSavedView(view: id.uuidString, settings: changes.settings)
        guard let saved = await output(of: edit) else { return }
        if options.settings == changes.settings {
            discardChanges(to: id)
        } else {
            unsavedChanges[id]?.base = saved.settings  // Changed further while it was saved.
        }
    }

    /// Shows the open Saved view as it is saved.
    public func resetView() {
        if case .saved(let id) = view { discardChanges(to: id) }
    }

    /// The name of the open view, as the sidebar has it.
    private var nameOfView: String {
        switch view {
        case .today: "Today"
        case .allTasks: "All Tasks"
        case .withoutProject: "No Project"
        case .project(let id): projects.first { $0.id == id }?.name ?? "Project"
        case .epic(let id, _): epics.first { $0.id == id }?.name ?? "Epic"
        case .sprint(let number, _): Sprint.name(number)
        case .saved(let id): savedView(id)?.name ?? "View"
        }
    }

    // MARK: Changing Saved views

    /// What is nil stays as it is.
    public func editSavedView(_ id: SavedView.ID, name: String? = nil, icon: SavedViewIcon? = nil) async {
        await run(EditSavedView(view: id.uuidString, name: name, icon: icon))
    }

    public func setPinned(_ isPinned: Bool, for id: SavedView.ID) async {
        await run(EditSavedView(view: id.uuidString, isPinned: isPinned))
    }

    /// Puts a Saved view right after or right before another one, pinned or not like that one.
    public func moveSavedView(
        _ id: SavedView.ID, after: SavedView.ID? = nil, before: SavedView.ID? = nil
    ) async {
        await run(MoveSavedView(view: id.uuidString, after: after?.uuidString, before: before?.uuidString))
    }

    /// Makes a copy, as the view is saved, opens and returns it.
    @discardableResult
    public func duplicateSavedView(_ id: SavedView.ID) async -> SavedView? {
        guard let copy = await output(of: DuplicateSavedView(view: id.uuidString)) else { return nil }
        open(.saved(copy.id))
        await refresh()
        return copy
    }

    /// Deletes a Saved view; Today opens when it was open. False when it could not be deleted.
    @discardableResult
    public func deleteSavedView(_ id: SavedView.ID) async -> Bool {
        let wasOpen = view == .saved(id)
        if wasOpen { open(.today) }
        let isDeleted = await run(DeleteSavedView(view: id.uuidString))
        if !isDeleted, wasOpen { open(.saved(id)) }
        return isDeleted
    }

    // MARK: Unsaved changes

    /// The settings to open a Saved view with.
    func settings(ofSavedView id: SavedView.ID) -> ViewSettings {
        unsavedChanges[id]?.settings ?? savedView(id)?.settings ?? ViewSettings()
    }

    /// The user changed the options of a Saved view.
    func noteSettings(_ settings: ViewSettings, ofSavedView id: SavedView.ID) {
        guard let saved = savedView(id) else { return }  // Not loaded yet, or deleted.
        unsavedChanges[id] = settings.isSame(as: saved.settings)
            ? nil : UnsavedViewChanges(settings: settings, base: unsavedChanges[id]?.base ?? saved.settings)
    }

    /// Takes in the Saved views as they are now. One without changes made here shows what is saved.
    func take(_ views: [SavedView]) {
        if views != savedViews { savedViews = views }
        for view in views {
            if unsavedChanges[view.id]?.settings.isSame(as: view.settings) ?? false { unsavedChanges[view.id] = nil }
            guard unsavedChanges[view.id] == nil, let options = openedOptions(of: .saved(view.id)),
                  !options.settings.isSame(as: view.settings) else { continue }
            options.show(view.settings)
        }
    }

    private func discardChanges(to id: SavedView.ID) {
        unsavedChanges[id] = nil
        if let saved = savedView(id) { openedOptions(of: .saved(id))?.show(saved.settings) }
    }
}

extension TaskFilter {
    /// What a new Task needs to pass the filter, as far as its conditions ask for one value.
    func newTaskFields(projects: [Project]) -> TaskFields {
        var fields = TaskFields()
        let conditions = conditions ?? []
        let needsAll = match.map { $0.known == .all } ?? true
        guard needsAll || conditions.count + (groups ?? []).count < 2 else { return fields }
        for condition in conditions {
            guard [.isOneOf, .includesAny, .includesAll].contains(condition.operator.known),
                  let values = condition.values, !values.isEmpty,
                  values.count == 1 || condition.operator.known == .includesAll else { continue }
            fields.take(values, of: condition.property.known, projects: projects)
        }
        return fields
    }
}

private extension TaskFields {
    /// Takes what a condition on `property` asks for; most properties are left to the user.
    mutating func take(_ values: [String], of property: TaskProperty?, projects: [Project]) {
        guard let value = values.first else { return }
        switch property {
        case .project: projectKey = projects.first { $0.id.uuidString == value }?.key
        case .priority: priority = Priority(rawValue: value)
        case .label: addLabels = (addLabels ?? []) + values
        case .agent: agent = value
        case .epic: epic = value
        case .milestone: milestone = value
        case .sprint: sprint = value
        default: break
        }
    }
}
