/// Subtasks and Relations from the keyboard and the menus of the list, the board and the page.
extension TaskActionsModel {
    func performOnConnections(_ action: AppAction, row: Row?) -> Bool {
        if action == .addSubtask {
            addSubtask(on: row)
            return true
        }
        guard let connection = TaskConnection.allCases.first(where: { $0.action == action }) else { return false }
        openMenu(for: connection, on: row)
        return true
    }

    /// On a page the field for a subtask, otherwise the dialog for a new Task below the one Task the action is for.
    private func addSubtask(on row: Row?) {
        if row == nil, let page = activePage {
            page.openMenu = nil
            page.isAddingSubtask = true
            return
        }
        guard navigator.openTask == nil else { return }  // The page is still loading.
        let tasks = target(on: row)
        guard tasks.count == 1, let parent = tasks.first else {
            if tasks.count > 1 { notice = "Choose one Task to add a subtask to." }
            return
        }
        startNewTask(with: TaskFields(parent: parent.uuidString))
    }

    /// Opens the menu of Tasks to link to: on the page the user looks at, otherwise next to the row.
    private func openMenu(for connection: TaskConnection, on row: Row?) {
        if row == nil {
            if let page = activePage {
                page.openMenu = .connection(connection)
                return
            }
            guard navigator.openTask == nil else { return }  // The page is still loading.
        }
        let tasks = target(on: row).compactMap(task)
        guard !tasks.isEmpty, let row = row ?? menuRow(for: tasks.map(\.id)) else { return }
        let content = PropertyMenuModel.tasks(
            connection, of: tasks.map(\.id), hasParent: tasks.contains { $0.parentID != nil },
            commands: tracker.commands)
        if tasks.count > 1 { content.prompt = "\(connection.name)… (\(tasks.count) Tasks)" }
        menu = OpenMenu(purpose: .connection(connection), tasks: tasks, row: row, content: content)
    }

    /// Links the Tasks of the menu to what was chosen in it, as one change.
    func connect(_ connection: TaskConnection, _ tasks: [Task], to choice: PropertyChoice) {
        guard case .task(let other) = choice,
              let command = connection.command(for: tasks.map(\.id), with: other?.id) else { return }
        enqueue { [self] in await run(command) }
    }
}

extension TaskActionsModel.OpenMenu {
    /// What choosing in it changes.
    enum Purpose {
        case property(EditableProperty)
        case connection(TaskConnection)
    }
}
