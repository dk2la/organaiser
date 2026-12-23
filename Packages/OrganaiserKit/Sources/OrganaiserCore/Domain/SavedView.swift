import Foundation

/// A named set of filters and display options over Tasks that the user can open again, on every device.
public struct SavedView: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    /// Unique among the Saved views (case-insensitive).
    public var name: String
    private var iconName: String?
    /// Whether the sidebar shows it.
    public var isPinned: Bool
    /// Its place among the pinned Saved views, or among the others: a text that sorts by its characters, made like
    /// those of the Manual order (`OrderText`).
    var position: String
    /// What it shows, whole. It keeps what a later version of the app added.
    public var settings: ViewSettings
    public let createdAt: Date

    public init(
        id: UUID, name: String, icon: SavedViewIcon = .view, isPinned: Bool = false, settings: ViewSettings,
        position: String, createdAt: Date
    ) {
        self.id = id
        self.name = name
        self.isPinned = isPinned
        self.position = position
        self.settings = settings
        self.createdAt = createdAt
        self.icon = icon
    }

    /// `.view` when a later version stored an icon this one does not know; that one is kept until it is changed here.
    public var icon: SavedViewIcon {
        get { iconName.flatMap(SavedViewIcon.init(rawValue:)) ?? .view }
        set { iconName = newValue == .view ? nil : newValue.rawValue }
    }

    /// Also an icon this version does not know.
    mutating func copyIcon(of other: SavedView) { iconName = other.iconName }

    private enum CodingKeys: String, CodingKey {
        case id, name, isPinned, position, settings, createdAt
        case iconName = "icon"
    }

    static func < (lhs: SavedView, rhs: SavedView) -> Bool {
        (lhs.isPinned ? 0 : 1, lhs.position, lhs.createdAt, lhs.id.uuidString)
            < (rhs.isPinned ? 0 : 1, rhs.position, rhs.createdAt, rhs.id.uuidString)
    }
}

/// The icons of Saved views. The design layer decides how each looks. The raw values are stored: never change them.
public enum SavedViewIcon: String, Hashable, Codable, Sendable, CaseIterable, ArgumentSchemaProviding {
    /// The icon of a view for which none was chosen.
    case view
    case star
    case heart
    case flag
    case flame
    case bolt
    case bell
    case bug
    case idea
    case work
    case home
    case person
    case people
    case calendar
    case clock
    case folder
    case book
    case tools
    case cart
    case travel

    /// The name shown to the user, e.g. "Star".
    public var name: String { rawValue.capitalizedFirstLetter }
}
