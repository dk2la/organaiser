/// Renames a Saved view, changes its icon, pins it or saves other settings. Arguments left out stay as they are.
public struct EditSavedView: Command {
    public static let name = "edit_saved_view"
    public static let summary = """
        Change the name, the icon or the settings of a Saved view, or pin it to the sidebar. Leave an argument out to \
        keep it. A view that gets pinned goes after the other pinned ones; move_saved_view changes the order.
        """
    public static let argumentDescriptions = [
        "view": SavedViewArguments.view,
        "name": "The new name.",
        "icon": SavedViewArguments.icon,
        "isPinned": SavedViewArguments.isPinned,
        "settings": SavedViewArguments.settings + """
             They replace all settings of the view: to change one, send those list_saved_views returns with the change.
            """
    ]

    public var view: String
    public var name: String?
    public var icon: SavedViewIcon?
    public var isPinned: Bool?
    public var settings: ViewSettings?

    public init(
        view: String, name: String? = nil, icon: SavedViewIcon? = nil, isPinned: Bool? = nil,
        settings: ViewSettings? = nil
    ) {
        self.view = view
        self.name = name
        self.icon = icon
        self.isPinned = isPinned
        self.settings = settings
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> SavedView {
        var view = try context.state.savedView(view)
        if let name { view.name = try context.state.validSavedViewName(name, excluding: view.id) }
        if let icon { view.icon = icon }
        if let isPinned, isPinned != view.isPinned {
            view.isPinned = isPinned
            view.position = context.state.lastPosition(for: view.id, isPinned: isPinned, now: context.now)
        }
        if let settings { view.settings = try context.storable(settings, replacing: view.settings) }
        context.state.savedViews[view.id] = view
        return view
    }
}

/// Deletes a Saved view. Its Tasks stay as they are.
public struct DeleteSavedView: Command {
    public static let name = "delete_saved_view"
    public static let summary = """
        Delete a Saved view. The Tasks it shows stay as they are. The deletion can be undone from the Activity log.
        """
    public static let argumentDescriptions = ["view": SavedViewArguments.view]

    public var view: String

    public init(view: String) {
        self.view = view
    }

    public func execute(in context: inout CommandContext) throws(CommandError) {
        context.state.savedViews[try context.state.savedView(view).id] = nil
    }
}

/// Puts a Saved view next to another one.
public struct MoveSavedView: Command {
    public static let name = "move_saved_view"
    public static let summary = """
        Move a Saved view right after or right before another one. Pinned views come before the others: next to a \
        pinned view it gets pinned, and next to one that is not it is no longer pinned.
        """
    public static let argumentDescriptions = [
        "view": SavedViewArguments.view,
        "after": "The Saved view (name or id) to put it right after.",
        "before": "Instead of after: the Saved view (name or id) to put it right before."
    ]

    public var view: String
    public var after: String?
    public var before: String?

    public init(view: String, after: String? = nil, before: String? = nil) {
        self.view = view
        self.after = after
        self.before = before
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> SavedView {
        let state = context.state
        var view = try state.savedView(view)
        guard let reference = after ?? before, after == nil || before == nil else {
            throw .validation(field: "after", message: "Give the Saved view to put it after or the one to put it before.")
        }
        let field = after == nil ? "before" : "after"
        let neighbour = try state.savedView(reference, field: field)
        guard neighbour.id != view.id else {
            throw .validation(field: field, message: "“\(view.name)” cannot be put next to itself.")
        }
        let section = state.orderedSavedViews.filter { $0.isPinned == neighbour.isPinned }
        var order = section.filter { $0.id != view.id }
        guard let place = order.firstIndex(where: { $0.id == neighbour.id }) else { return view }
        let index = after == nil ? place : place + 1
        order.insert(view, at: index)
        guard order.map(\.id) != section.map(\.id) else { return view }  // It is there already.
        let low = index > 0 ? order[index - 1].position : nil
        let high = index + 1 < order.count ? order[index + 1].position : nil
        view.position = switch (low, high) {
        case (let low?, let high?): OrderText.between(low, high, for: view.id)
        case (nil, let high?): OrderText.before(high, for: view.id)
        case (let low?, nil): OrderText.after(low, now: context.now, for: view.id)
        case (nil, nil): view.position
        }
        view.isPinned = neighbour.isPinned
        context.state.savedViews[view.id] = view
        return view
    }
}
