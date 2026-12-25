import Foundation

/// The texts, properties, menus and keys of the new-Task dialog.
///
/// A new property needs a place in `row`, and what the compiler asks for: whether it is used, its menu, and writing
/// the choice into the fields. What it can be set to comes with `NewTaskForm`.
extension NewTaskModel {
    // MARK: Texts

    public var title: String {
        get { content.title }
        set {
            // One line, also when several are pasted. Without a line break the spaces stay as they are typed.
            content.title = newValue.contains(where: \.isNewline) ? Self.oneLine(newValue) : newValue
            errorMessage = nil
        }
    }

    public var description: String {
        get { content.description }
        set { content.description = newValue }
    }

    public var subtasks: [Subtask] { content.subtasks }

    /// Adds an empty subtask, below `subtask` or at the end, and returns the one to write in: an empty one that is
    /// there already is used first.
    @discardableResult
    public func addSubtask(below subtask: Subtask.ID? = nil) -> Subtask.ID {
        let place = subtask.flatMap { id in subtasks.firstIndex { $0.id == id } }.map { $0 + 1 } ?? subtasks.count
        if place > 0, subtasks[place - 1].title.isEmpty { return subtasks[place - 1].id }
        if place < subtasks.count, subtasks[place].title.isEmpty { return subtasks[place].id }
        let new = Subtask()
        content.subtasks.insert(new, at: place)
        return new.id
    }

    /// What the user typed into a subtask. A pasted list becomes one subtask per line, and a line break at the end
    /// (Return on the iPhone) starts the next one. Returns the subtask to go on in, when that is another one.
    @discardableResult
    public func edit(_ subtask: Subtask.ID, title: String) -> Subtask.ID? {
        guard let index = subtasks.firstIndex(where: { $0.id == subtask }) else { return nil }
        guard title.contains(where: \.isNewline) else {
            content.subtasks[index].title = title
            return nil
        }
        let titles = PastedList.titles(in: title)
        guard titles.count > 1 else {
            content.subtasks[index].title = title.trimmingCharacters(in: .newlines)
            return title.last?.isNewline == true ? addSubtask(below: subtask) : nil
        }
        let new = titles.dropFirst().map { Subtask(NewTask(title: $0)) }
        content.subtasks[index].title = titles[0]
        content.subtasks.insert(contentsOf: new, at: index + 1)
        return new.last?.id
    }

    /// Returns the subtask above, to go on in; nil when there is none.
    @discardableResult
    public func removeSubtask(_ subtask: Subtask.ID) -> Subtask.ID? {
        guard let index = subtasks.firstIndex(where: { $0.id == subtask }) else { return nil }
        content.subtasks.remove(at: index)
        return index > 0 ? subtasks[index - 1].id : nil
    }

    // MARK: Properties

    /// The properties of the row below the text, in order. The Project stands above the title.
    static let row: [EditableProperty] = [
        .status, .priority, .estimate, .labels, .epic, .sprint, .plannedDate, .deadline, .agent
    ]

    /// The properties to show: those the Project uses, and any that has a value.
    public var properties: [EditableProperty] {
        guard let form, let values else { return [] }
        return Self.row.filter { Self.isUsed($0, in: form) || $0.isSet(in: values) }
    }

    /// Whether the Project uses the property: there is something to set it to. A label can be made in its menu.
    private static func isUsed(_ property: EditableProperty, in form: NewTaskForm) -> Bool {
        switch property {
        case .estimate: form.project?.estimateSettings?.values.isEmpty == false
        case .agent: !form.agents.isEmpty
        case .epic: form.epics.contains { !$0.state.isClosed }
        case .sprint: !form.sprints.isEmpty
        case .status, .priority, .labels, .project, .plannedDate, .deadline: true
        }
    }

    /// The values the Task gets; nil until the form is loaded.
    public var values: TaskPropertyValues? {
        guard let form else { return nil }
        let fields = content.fields
        let labels = Set(fields.labels ?? [])
        let status = form.statuses.first { $0.id.uuidString == fields.status }
        return TaskPropertyValues(
            status: status ?? form.status, priority: fields.priority,
            estimate: fields.estimate.flatMap { form.project?.estimateSettings?.value(of: $0) },
            labels: form.labels.filter { labels.contains($0.id.uuidString) }, agent: fields.agent,
            project: form.projects.first { $0.id.uuidString == fields.projectKey },
            epic: form.epics.first { $0.id.uuidString == fields.epic },
            milestone: form.milestone.flatMap { $0.id.uuidString == fields.milestone ? $0 : nil },
            sprint: form.sprint, plannedDate: fields.plannedDate, deadline: fields.deadline)
    }

    // swiftlint:disable:next cyclomatic_complexity
    func menu(_ property: EditableProperty) -> PropertyMenuModel? {
        guard let form, let values else { return nil }
        return switch property {
        case .status: .status(form.statuses, current: values.status)
        case .priority: .priority(current: values.priority)
        case .estimate: .estimate(form.project?.estimateSettings?.values ?? [], current: values.estimate)
        case .labels: .labels(form.labels, current: values.labels, project: values.project)
        case .agent: .agent(form.agents, current: values.agent)
        case .project: .project(form.projects, current: values.project)
        case .epic: .epic(form.epics, current: values.epic)
        case .sprint: .sprint(form.sprints, current: values.sprint, in: commands.locale)
        case .plannedDate: .day(.plannedDate, commands: commands, current: values.plannedDate)
        case .deadline: .day(.deadline, commands: commands, current: values.deadline)
        }
    }

    /// Takes over what was chosen in the open menu and closes it, except the one of labels, which stays for more.
    public func choose(_ choice: PropertyChoice) async {
        guard let property = openMenu else { return }
        if case .newLabel(let new) = choice { return await makeLabel(new) }
        if case .label = choice {} else { openMenu = nil }
        errorMessage = nil
        set(property, to: choice)
        if property == .project { leftOut = [] }
        // Another Project has other Statuses and labels, and a subtask takes the epic and the sprint of its parent only
        // in the same Project: show that at once. The form knows which sprint the Task gets.
        if property == .project || property == .sprint || form?.parent != nil { await fit() }
    }

    /// Makes the label right away, also when the Task is not created in the end, and marks it.
    private func makeLabel(_ new: NewLabel) async {
        errorMessage = nil
        let menu = menuContent
        do {
            let label = try await commands.execute(new.command, as: .user)
            menu?.add(label)
            set(.labels, to: .label(label, isOn: true))
            await fit()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // swiftlint:disable:next cyclomatic_complexity
    private func set(_ property: EditableProperty, to choice: PropertyChoice) {
        if let field = property.fieldFromParent {
            content.cleared.removeAll { $0 == field }
            if choice.isNone, content.fields.parent != nil { content.cleared.append(field) }
        }
        switch choice {
        case .status(let status): content.fields.status = status.id.uuidString
        case .priority(let priority): content.fields.priority = priority
        case .estimate(let value): content.fields.estimate = value?.points
        case .label(let label, let isOn):
            let others = (content.fields.labels ?? []).filter { $0 != label.id.uuidString }
            let labels = isOn ? others + [label.id.uuidString] : others
            content.fields.labels = labels.isEmpty ? nil : labels
        case .agent(let agent): content.fields.agent = agent
        case .project(let project): content.fields.projectKey = project?.id.uuidString
        case .epic(let epic):
            guard epic?.id.uuidString != content.fields.epic else { return }
            (content.fields.epic, content.fields.milestone) = (epic?.id.uuidString, nil)
        case .sprint(let sprint): content.fields.sprint = sprint?.id.uuidString
        case .day(let day):
            if property == .deadline { content.fields.deadline = day } else { content.fields.plannedDate = day }
        case .milestone(let milestone):
            (content.fields.epic, content.fields.milestone) = (milestone.epicID.uuidString, milestone.id.uuidString)
        default: break  // Not a value of a Task.
        }
    }

    // MARK: Keys

    /// Opens what a pressed key stands for and returns true, or false for a key that goes on to the text or the view.
    ///
    /// The keys are those on a Task (`S`, `P`, `L` and so on). While a text has the focus these letters type, so
    /// there they need Control: `⌃S`, `⌃L`, `⌃⇧D`. Keys with Command, such as `⇧⌘M`, are the same in both. `⌃A`, `⌃D`
    /// and `⌃P` move the cursor and delete in every text of the Mac, so those properties have no key while typing.
    public func press(_ key: PressedKey, isEditingText: Bool) -> Bool {
        guard !isAskingToSaveDraft, !isCreating, let property = property(for: key, isEditingText: isEditingText),
              property == .project || properties.contains(property) else { return false }
        openMenu = property
        return true
    }

    private func property(for key: PressedKey, isEditingText: Bool) -> EditableProperty? {
        var key = key
        if isEditingText, !key.modifiers.contains(.command) {
            guard key.modifiers.remove(.control) != nil else { return nil }
            if key.combinations.contains(where: Self.textKeys.contains) { return nil }
        }
        var matcher = ShortcutMatcher()
        guard case .action(let action) = matcher.press(key, in: .dialog, at: 0) else { return nil }
        return EditableProperty.allCases.first { $0.action == action }
    }

    /// The letters that edit a text together with Control.
    private static let textKeys: Set<KeyCombination> = [KeyCombination("a"), KeyCombination("d"), KeyCombination("p")]

    /// The keys that open the menu of a property, for its tooltip: "P" or, while typing, "⌃P".
    public static func readableKeys(of property: EditableProperty, isEditingText: Bool = false) -> String? {
        guard let keys = property.action.shortcuts.first?.keys.first else { return nil }
        guard isEditingText, !keys.modifiers.contains(.command) else { return keys.description }
        guard !textKeys.contains(keys) else { return nil }
        return KeyCombination(keys.key, keys.modifiers.union([.control])).description
    }
}

private extension EditableProperty {
    /// The field of the property when a subtask takes it from its parent: then having none has to be said.
    var fieldFromParent: ClearableTaskField? {
        switch self {
        case .project: .projectKey
        case .priority: .priority
        case .epic: .epic
        case .sprint: .sprint
        case .status, .estimate, .labels, .agent, .plannedDate, .deadline: nil
        }
    }
}

private extension PropertyChoice {
    /// Whether it is "No Project", "No priority", "No epic" or "No sprint".
    var isNone: Bool {
        switch self {
        case .project(nil), .priority(nil), .epic(nil), .sprint(nil): true
        default: false
        }
    }
}
