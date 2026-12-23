/// Saves filters and display options as a view under a name.
public struct CreateSavedView: Command {
    public static let name = "create_saved_view"
    public static let summary = """
        Create a Saved view: filters, grouping, ordering and layout under a name, which the user opens from the \
        sidebar on every device and list_saved_view_tasks runs. Names are unique (case-insensitive).
        """
    public static let argumentDescriptions = [
        "name": "The name, e.g. “Work this week”.",
        "icon": SavedViewArguments.icon,
        "isPinned": SavedViewArguments.isPinned + " Omit for no.",
        "settings": SavedViewArguments.settings + " Omit for a plain list of every Task."
    ]

    public var name: String
    public var icon: SavedViewIcon?
    public var isPinned: Bool?
    public var settings: ViewSettings?

    public init(
        name: String, icon: SavedViewIcon? = nil, isPinned: Bool? = nil, settings: ViewSettings? = nil
    ) {
        self.name = name
        self.icon = icon
        self.isPinned = isPinned
        self.settings = settings
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> SavedView {
        let id = context.newID()
        let isPinned = isPinned ?? false
        let view = SavedView(
            id: id, name: try context.state.validSavedViewName(name), icon: icon ?? .view, isPinned: isPinned,
            settings: try context.storable(settings ?? ViewSettings()),
            position: context.state.lastPosition(for: id, isPinned: isPinned, now: context.now), createdAt: context.now)
        context.state.savedViews[id] = view
        return view
    }
}

/// Makes a Saved view like another one.
public struct DuplicateSavedView: Command {
    public static let name = "duplicate_saved_view"
    public static let summary = "Create a copy of a Saved view with the same icon and settings. The copy is not pinned."
    public static let argumentDescriptions = [
        "view": SavedViewArguments.view,
        "name": "The name of the copy; omit for the same name with a number, e.g. “Work 2”."
    ]

    public var view: String
    public var name: String?

    public init(view: String, name: String? = nil) {
        self.view = view
        self.name = name
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> SavedView {
        let state = context.state
        let original = try state.savedView(view)
        let id = context.newID()
        let name = try name.map { name throws(CommandError) in try state.validSavedViewName(name) }
            ?? Status.freeName(like: original.name, besides: state.savedViews.values.map(\.name))
        var copy = SavedView(
            id: id, name: name, settings: original.settings,
            position: state.lastPosition(for: id, isPinned: false, now: context.now), createdAt: context.now)
        copy.copyIcon(of: original)
        context.state.savedViews[id] = copy
        return copy
    }
}
