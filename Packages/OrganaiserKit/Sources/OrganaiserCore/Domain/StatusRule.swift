import Foundation

/// What can happen to a pull request that moves its Tasks. The raw values are stored: never change them.
public enum StatusRuleEvent: String, Hashable, Codable, Sendable, CaseIterable, ArgumentSchemaProviding {
    case drafted
    case opened
    case reviewRequested
    case readyForMerge
    case merged

    /// nil for a pull request that was closed without merging: nothing follows from that.
    init?(_ state: GitHubLink.State) {
        switch state {
        case .draft: self = .drafted
        case .open: self = .opened
        case .reviewRequested: self = .reviewRequested
        case .readyForMerge: self = .readyForMerge
        case .merged: self = .merged
        case .closed: return nil
        }
    }

    /// The name shown to the user.
    public var name: String {
        switch self {
        case .drafted: "Drafted"
        case .opened: "Opened"
        case .reviewRequested: "Review requested"
        case .readyForMerge: "Ready for merge"
        case .merged: "Merged"
        }
    }
}

/// To which Status the Tasks of a Project go when something happens to their pull requests, for one event and for
/// every target branch or those that fit a pattern.
///
/// Each one is a record of its own, so two devices can change different ones. Without a record the default counts:
/// see `TrackerState.status(after:on:in:)`.
public struct StatusRule: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let projectID: Project.ID
    public let event: Choice<StatusRuleEvent>
    /// The target branch, where `*` stands for any characters; nil for every branch.
    public let branch: String?
    /// The Status the Tasks go to, one of the Project's; nil when nothing happens to them.
    public var statusID: Status.ID?
    /// The category that Status had when it was chosen. Should the Status be deleted, the Tasks go to the first one of
    /// the category, like the Tasks that were in it.
    public var category: Choice<StatusCategory>?

    init(_ event: StatusRuleEvent, on branch: String?, in project: Project.ID, status: Status?) {
        id = Self.id(of: event, on: branch, in: project)
        projectID = project
        self.event = Choice(event)
        self.branch = branch
        statusID = status?.id
        category = status.map { Choice($0.category) }
    }

    /// Stored ids depend on this: never change it.
    static func id(of event: StatusRuleEvent, on branch: String?, in project: Project.ID) -> UUID {
        UUID(derivedFrom: [UUID(derivedFrom: "status rule \(event.rawValue) \(branch ?? "")"), project])
    }

    /// E.g. "the Status rule for pull requests merged into “release/*”".
    var readableName: String {
        let what = switch event.known {
        case .drafted: "drafted"
        case .opened: "opened"
        case .reviewRequested: "waiting for a review"
        case .readyForMerge: "ready for merge"
        case .merged: "merged"
        case nil: "of a kind only a newer version knows"
        }
        return "the Status rule for pull requests \(what)" + (branch.map { " into “\($0)”" } ?? "")
    }
}

/// The name of a branch, or a pattern for several: `*` stands for any number of characters, also `/`.
struct BranchPattern: Hashable, Comparable {
    let text: String

    var isExact: Bool { !text.contains("*") }

    /// Git tells upper from lower case, and so does this.
    func matches(_ branch: String) -> Bool {
        let parts = text.split(separator: "*", omittingEmptySubsequences: false)
        guard parts.count > 1, let start = parts.first, let end = parts.last else { return text == branch }
        guard branch.hasPrefix(start) else { return false }
        var rest = branch.dropFirst(start.count)
        for part in parts.dropFirst().dropLast() where !part.isEmpty {
            guard let found = rest.range(of: part) else { return false }
            rest = rest[found.upperBound...]
        }
        return rest.count >= end.count && rest.hasSuffix(end)
    }

    /// The more specific one first: a name before every pattern, then the pattern that says more.
    static func < (lhs: BranchPattern, rhs: BranchPattern) -> Bool {
        let length = { (pattern: BranchPattern) in pattern.text.filter { $0 != "*" }.count }
        return (lhs.isExact ? 0 : 1, -length(lhs), lhs.text) < (rhs.isExact ? 0 : 1, -length(rhs), rhs.text)
    }
}
