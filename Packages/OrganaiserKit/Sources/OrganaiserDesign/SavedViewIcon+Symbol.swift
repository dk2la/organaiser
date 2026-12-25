import OrganaiserCore

extension SavedViewIcon {
    /// The SF Symbol it is drawn with.
    public var systemImage: String {
        switch self {
        case .view: "line.3.horizontal.decrease"
        case .star: "star"
        case .heart: "heart"
        case .flag: "flag"
        case .flame: "flame"
        case .bolt: "bolt"
        case .bell: "bell"
        case .bug: "ladybug"
        case .idea: "lightbulb"
        case .work: "briefcase"
        case .home: "house"
        case .person: "person"
        case .people: "person.2"
        case .calendar: "calendar"
        case .clock: "clock"
        case .folder: "folder"
        case .book: "book"
        case .tools: "wrench.and.screwdriver"
        case .cart: "cart"
        case .travel: "airplane"
        }
    }
}
