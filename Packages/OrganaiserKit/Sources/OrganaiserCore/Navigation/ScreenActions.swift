/// A screen outside the Tracker that takes actions from the keys and the command palette. It says what it can do now;
/// `TaskActionsModel` asks the one the user sees before it does anything itself.
@MainActor
public protocol ScreenActions: AnyObject {
    var area: Area { get }
    /// What `itemActions` are for, such as the title of the highlighted Note; nil when nothing is highlighted.
    var subjectName: String? { get }
    /// The actions for what is highlighted.
    var itemActions: [AppAction] { get }
    /// The title over `itemActions` in the command palette, such as "This note" or "3 notes".
    var itemsTitle: String { get }
    /// The actions whose keys the screen takes also while the user types in it.
    var actionsWhileTyping: Set<AppAction> { get }
    /// The actions for the screen as a whole.
    var screenActions: [AppAction] { get }
    /// False when the action is not for this screen.
    func perform(_ action: AppAction) -> Bool
}

extension ScreenActions {
    public var itemsTitle: String { "Actions" }
    public var actionsWhileTyping: Set<AppAction> { [] }
}

/// The Calendar's actions. The shown week or month sets what they do.
@MainActor
public final class CalendarScreenActions: ScreenActions {
    public var handlers: [AppAction: @MainActor () -> Void] = [:]

    public init() {}

    public var area: Area { .calendar }
    public var subjectName: String? { nil }
    public var itemActions: [AppAction] { [] }
    public var screenActions: [AppAction] { ActionGroup.calendar.actions.filter { handlers[$0] != nil } }

    public func perform(_ action: AppAction) -> Bool {
        guard let handler = handlers[action] else { return false }
        handler()
        return true
    }
}
