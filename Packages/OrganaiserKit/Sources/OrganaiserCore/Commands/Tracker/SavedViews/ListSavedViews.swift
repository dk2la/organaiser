/// The Saved views, those in the sidebar first.
public struct ListSavedViews: Query {
    public static let name = "list_saved_views"
    public static let summary = """
        List the Saved views with their ids, names, icons and settings: the pinned ones, then the others, each in the \
        user's order. list_saved_view_tasks returns the Tasks of one.
        """

    public init() {}

    public func execute(in context: inout CommandContext) throws(CommandError) -> [SavedView] {
        context.state.orderedSavedViews
    }
}

/// The Tasks a Saved view shows, as it is saved: changes the user has not saved yet stay on their device.
public struct ListSavedViewTasks: Query {
    public static let name = "list_saved_view_tasks"
    public static let summary = """
        List the Tasks of a Saved view, grouped and ordered as it says; the result is like that of list_tasks. \
        missingProjects names Projects of its filter that are in Trash or no longer exist.
        """
    public static let argumentDescriptions = ["view": SavedViewArguments.view]

    public var view: String

    public init(view: String) {
        self.view = view
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> ViewResult {
        try ListTasks(try context.state.savedView(view).settings.query()).execute(in: &context)
    }
}
