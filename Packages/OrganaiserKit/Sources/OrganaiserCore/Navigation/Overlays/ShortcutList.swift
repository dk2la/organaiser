/// The list of keyboard shortcuts (`?`): first what is used most, in words of its own, then every other action that
/// has keys, group by group. All keys come from `AppAction`.
public enum ShortcutList {
    public struct Row: Hashable, Sendable, Identifiable {
        public let title: String
        /// Each way to press it, the main one first.
        public let keys: [String]

        public var id: String { title }
    }

    public struct Section: Hashable, Sendable, Identifiable {
        /// nil for the rows at the top.
        public let title: String?
        public let rows: [Row]
        /// What to know about the keys of the section.
        public var note: String?

        public var id: String { title ?? "" }
    }

    /// The actions the rows at the top stand for.
    static let mainActions: Set<AppAction> = [
        .commandPalette, .newNote, .newEvent, .newTask, .quickEntry, .dictate, .toggleSelection, .moveToProject,
        .moveToTrash, .undo, .showShortcuts
    ]

    @MainActor public static let sections: [Section] = {
        let others = ActionGroup.allCases.map { group in
            Section(
                title: group.title,
                rows: group.actionsWithKeys
                    .filter { !mainActions.contains($0) || $0.readableKeys.count > 1 }
                    .map { Row(title: $0.name, keys: $0.readableKeys) },
                note: group == .newTaskDialog ? newTaskNote : nil)
        }
        return [Section(title: nil, rows: main)] + others.filter { !$0.rows.isEmpty } + [text]
    }()

    /// What the editor of Notes and descriptions does; it is no `AppAction`, because it needs the cursor in a text.
    private static let text = Section(title: "Text", rows: [
        Row(title: "Kinds of blocks", keys: ["/"]),
        Row(title: "Bold", keys: [KeyCombination("b", [.command]).description]),
        Row(title: "Italic", keys: [KeyCombination("i", [.command]).description]),
        Row(title: "Link", keys: [KeyCombination("k", [.shift, .command]).description]),
        Row(title: "Tick the checkbox", keys: [KeyCombination("u", [.shift, .command]).description])
    ])

    private static let main: [Row] = [
        Row(title: "Commands", keys: [main(.commandPalette)]),
        Row(title: "Create here", keys: [single(.newNote)]),
        Row(title: "Quick entry", keys: [main(.quickEntry)]),
        Row(title: "Dictate", keys: [main(.dictate)]),
        Row(title: "Next, previous", keys: [single(.highlightNext) + " " + single(.highlightPrevious)]),
        Row(title: "Write in the note", keys: [KeyCombination(.return).description]),
        Row(title: "Leave the text", keys: [KeyCombination(.escape).description]),
        Row(title: "Select", keys: [main(.toggleSelection)]),
        Row(title: "Move to Project", keys: [main(.moveToProject)]),
        Row(title: "Find Tasks", keys: [KeyCombination(.return, [.command]).description]),
        Row(title: "Move to Trash", keys: [main(.moveToTrash)]),
        Row(title: "Undo", keys: [main(.undo)]),
        Row(title: "Go to Notes, Calendar, Tracker", keys: [goTo]),
        Row(title: "This list", keys: [main(.showShortcuts)])
    ]

    /// "G then N C T"
    private static var goTo: String {
        let keys = [Area.notes, .calendar, .tracker].compactMap { area in
            AppAction.showArea(area).shortcuts.lazy.map(\.keys).first { $0.second != nil }
        }
        return "\(keys[0].first) then " + keys.compactMap { $0.second?.description }.joined(separator: " ")
    }

    private static func main(_ action: AppAction) -> String { action.readableKeys.first ?? "" }

    /// The shortcut that is one letter.
    private static func single(_ action: AppAction) -> String {
        action.shortcuts.map(\.keys.description).first { $0.count == 1 && $0.first?.isLetter == true } ?? ""
    }

    @MainActor private static var newTaskNote: String? {
        NewTaskModel.readableKeys(of: .status, isEditingText: true).map { keys in
            """
            While you type, the keys that set a property need Control: \(keys) for the Status. ⌃A, ⌃D and ⌃P edit \
            the text, as everywhere on the Mac.
            """
        }
    }
}
