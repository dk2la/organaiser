/// The CloudKit environment a build talks to. Each has its own database, so each has its own local file:
/// the file holds the engine's state and the server's record metadata, which mean nothing in the other one.
public enum CloudKitEnvironment: Sendable {
    /// Builds run from Xcode.
    case development
    /// TestFlight, App Store and Developer ID builds.
    case production

    /// Development keeps the name the file had before the two were separate: only development builds synced then.
    public var syncFileName: String {
        switch self {
        case .development: "Tracker-CloudKit.json"
        case .production: "Tracker-CloudKit-Production.json"
        }
    }
}
