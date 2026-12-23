import OrganaiserCore

/// The fields of the Task page that can have the keyboard focus.
enum TaskPageField: Hashable {
    case title
    case description
    case item(ChecklistItem.ID)
    case newItem
}

extension TaskPageModel {
    /// Saves the field the user has just left.
    func save(leaving field: TaskPageField?) async {
        switch field {
        case .title: await saveTitle()
        case .description: await saveDescription()
        case .item(let item): await saveItem(item)
        case .newItem: await addItem()
        case nil: break
        }
    }
}
