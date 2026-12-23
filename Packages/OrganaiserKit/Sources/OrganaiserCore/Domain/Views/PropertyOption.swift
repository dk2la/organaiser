import Foundation

/// One of the values of a property such as Project or priority.
public struct PropertyOption: Hashable, Sendable, Identifiable {
    /// The value in `TaskGroup.value` and in stored conditions.
    public var id: String
    /// Ids that stand for it too, e.g. of a label merged into this one.
    var otherIDs: [String] = []
    /// The ids it stands for at the moment, for one that is no value of a Task itself, such as the current sprint.
    var standsFor: [String] = []
    /// The name shown to the user.
    public var name: String
    /// What an Agent gives besides the id and the name, e.g. the Project key.
    public var key: String
    /// Tells options with the same name apart, e.g. the Project of a Status; nil when the name is enough.
    public var detail: String?
    /// nil when the option has no icon of its own.
    public var icon: PropertyIcon?
    /// Whether a board that shows empty groups shows this one without Tasks.
    var isShownEmpty = true
    /// The values a Task with this one has for other properties.
    var implied: [TaskProperty: [String]]

    init(
        id: String, name: String, key: String? = nil, detail: String? = nil, icon: PropertyIcon? = nil,
        implied: [TaskProperty: [String]] = [:]
    ) {
        self.id = id
        self.name = name
        self.key = key ?? name
        self.detail = detail
        self.icon = icon
        self.implied = implied
    }

    /// A value of an enum: its raw value is both the id and what an Agent gives.
    init(value: String, name: String, icon: PropertyIcon? = nil) {
        self.init(id: value, name: name, key: value, icon: icon)
    }
}

/// Which icon stands for a property or a value of it. The design layer decides how it looks.
public enum PropertyIcon: Hashable, Sendable {
    case property(TaskProperty)
    case status(StatusCategory)
    case priority(Priority)
    case label(LabelColor)
    case sprint(SprintPhase)
}

extension [PropertyOption] {
    /// The options a value of a condition stands for: by id, otherwise by key, otherwise by name, in any case.
    /// A name can stand for several, e.g. a Status in every Project.
    func options(for value: String) -> [PropertyOption] {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        func matching(_ field: KeyPath<PropertyOption, String>) -> [PropertyOption] {
            filter { $0[keyPath: field].caseInsensitiveCompare(value) == .orderedSame }
        }
        let merged = filter { $0.otherIDs.contains { $0.caseInsensitiveCompare(value) == .orderedSame } }
        return [matching(\.id), merged, matching(\.key), matching(\.name)].first { !$0.isEmpty } ?? []
    }
}
