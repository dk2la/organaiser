import Foundation

/// A label: a name and a color the user marks Tasks with. It is shared by all Tasks, or belongs to one Project and
/// is only for its Tasks. (The type is not called `Label` because SwiftUI has one.)
public struct TaskLabel: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    /// Unique among the shared labels, or among those of the Project (case-insensitive).
    public var name: String
    private var colorName: String
    /// The Project whose Tasks can have the label; nil for a shared one.
    public internal(set) var projectID: Project.ID?
    public let createdAt: Date
    /// The label that took this one over, because two devices made the same one while offline. Such a label is not
    /// shown; Tasks that have it show the other one. nil for every other label.
    public internal(set) var mergedInto: TaskLabel.ID?

    public init(
        id: UUID, name: String, color: LabelColor, projectID: Project.ID? = nil, createdAt: Date,
        mergedInto: TaskLabel.ID? = nil
    ) {
        self.id = id
        self.name = name
        self.colorName = color.rawValue
        self.projectID = projectID
        self.createdAt = createdAt
        self.mergedInto = mergedInto
    }

    /// Gray when a later version stored a color this one does not know; that color is kept until it is changed here.
    public var color: LabelColor {
        get { LabelColor(rawValue: colorName) ?? .gray }
        set { colorName = newValue.rawValue }
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, projectID, createdAt, mergedInto
        case colorName = "color"
    }
}

/// The colors of labels. The design layer decides how each looks in light and dark. The raw values are stored:
/// never change them.
public enum LabelColor: String, Hashable, Codable, Sendable, CaseIterable, ArgumentSchemaProviding {
    case gray
    case red
    case orange
    case yellow
    case green
    case teal
    case blue
    case purple
    case pink

    /// The name shown to the user, e.g. "Red".
    public var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// The color for a new label: the first of those that the fewest of `labels` have. Gray comes last, it says least.
    public static func leastUsed(in labels: [TaskLabel]) -> LabelColor {
        let colors = allCases.filter { $0 != .gray } + [.gray]
        let uses = Dictionary(grouping: labels, by: \.color).mapValues(\.count)
        return colors.min { uses[$0, default: 0] < uses[$1, default: 0] } ?? .gray
    }
}
