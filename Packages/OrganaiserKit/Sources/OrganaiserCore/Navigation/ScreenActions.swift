/// A screen outside the Tracker that takes actions from the keys and the command palette. It says what it can do now;
/// `TaskActionsModel` asks the one the user sees before it does anything itself.
@MainActor
public protocol ScreenActions: AnyObject {
    var area: Area { get }
    /// What `itemActions` are for, such as the title of the highlighted Note; nil when nothing is highlighted.
    var subjectName: String? { get }
    /// The actions for what is highlighted.
    var itemActions: [AppAction] { get }
    /// The actions for the screen as a whole.
    var screenActions: [AppAction] { get }
    /// False when the action is not for this screen.
    func perform(_ action: AppAction) -> Bool
}
