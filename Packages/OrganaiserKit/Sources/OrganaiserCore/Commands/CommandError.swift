import Foundation

/// Why a command failed. The UI shows `errorDescription`; the MCP server returns it to the Agent.
public enum CommandError: Error, Hashable, Sendable, LocalizedError {
    /// An argument is invalid; `field` names the argument (as in the command's JSON).
    case validation(field: String, message: String)
    /// Something the command refers to does not exist, e.g. an unknown Task key.
    case notFound(String)
    /// The store could not load or save; the command had no effect.
    case storageFailed(String)
    /// An Activity log entry cannot be undone, e.g. because a record changed since; the message says why.
    case cannotUndo(String)

    public var errorDescription: String? {
        switch self {
        case .validation(_, let message): message
        case .notFound(let what): "\(what) was not found."
        case .storageFailed(let reason): "Could not save the change: \(reason)"
        case .cannotUndo(let message): message
        }
    }
}
