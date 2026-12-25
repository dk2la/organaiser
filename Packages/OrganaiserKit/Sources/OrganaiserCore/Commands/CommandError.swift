import Foundation

/// Why a command failed. The UI shows `errorDescription`; the MCP server returns it to the Agent.
public enum CommandError: Error, Hashable, Sendable, LocalizedError {
    /// An argument is invalid; `field` names the argument (as in the command's JSON).
    case validation(field: String, message: String)
    /// Something the command refers to does not exist, e.g. an unknown Task key.
    case notFound(String)
    /// Another Project already uses this Project key (compared case-insensitively).
    case projectKeyInUse(String)
    /// The store could not load or save; the command had no effect.
    case storageFailed(String)
    /// The user has not granted access to their calendars; carries the current state.
    case calendarAccess(CalendarAuthorization)
    /// The calendar (named by its title) is read-only, e.g. a subscription or birthdays: its Events cannot change.
    case calendarReadOnly(String)
    /// The calendar (EventKit) reported an error.
    case calendarFailed(String)
    /// An Activity log entry cannot be undone, e.g. because a record changed since; the message says why.
    case cannotUndo(String)
    /// The only Status in its category cannot be deleted or change its category: every category keeps at least one.
    case onlyStatusInCategory(name: String, category: StatusCategory)
    /// The Task, Note or Project the command refers to is in Trash; carries its name, e.g. "Task T-1 “Buy milk”".
    case inTrash(String)
    /// A Capture step failed, e.g. the Proposal was already decided or the LLM could not be reached.
    indirect case capture(CaptureError)
    /// GitHub cannot be read here. What goes wrong while reading it is in the result of `RefreshGitHub`.
    case gitHub(GitHubUnavailable)
    /// One item of a bulk command is invalid, so nothing changed. `path` is its place in the arguments, e.g.
    /// `updates[1]`; `name` is what the caller knows it by (a Task key or a title) and may be empty.
    indirect case item(path: String, name: String, error: CommandError)

    public var errorDescription: String? {
        switch self {
        case .validation(_, let message): message
        case .notFound(let what): "\(what) was not found."
        case .projectKeyInUse(let key): "The Project key \(key) is already used by another Project."
        case .storageFailed(let reason): "Could not save the change: \(reason)"
        case .calendarAccess(.notDetermined):
            "Organaiser has not been given access to your calendars yet. Allow access to see your Events."
        case .calendarAccess(.restricted):
            "Access to calendars is restricted on this device (for example by Screen Time)."
        case .calendarAccess:
            "Organaiser has no access to your calendars. Allow it in System Settings > Privacy & Security > Calendars."
        case .calendarReadOnly(let title): "The calendar “\(title)” is read-only, so its Events cannot be changed."
        case .calendarFailed(let reason): "The calendar reported an error: \(reason)"
        case .cannotUndo(let message): message
        case .inTrash(let what): "\(what) is in Trash. Restore it from Trash first (restore_from_trash)."
        case .capture(let error): error.localizedDescription
        case .gitHub(let reason): reason.message
        case .item(let path, let name, let error):
            path + (name.isEmpty ? "" : " (\(name))") + ": \(error.localizedDescription) Nothing was changed."
        case .onlyStatusInCategory(let name, let category):
            "“\(name)” is the only Status in the category \(category.name), and every category keeps at least one. "
                + "Rename it, or add another Status to the category first."
        }
    }
}
