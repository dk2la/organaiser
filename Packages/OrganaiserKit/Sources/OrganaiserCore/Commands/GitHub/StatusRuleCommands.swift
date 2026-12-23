import Foundation

/// The Status rules of a Project for one target branch or pattern.
public struct BranchStatusRules: Hashable, Codable, Sendable, Identifiable {
    /// What happens for one event.
    public struct Outcome: Hashable, Codable, Sendable, Identifiable {
        public let event: StatusRuleEvent
        /// Whether these branches have a rule of their own for it; otherwise it is what applies to every branch, or the
        /// default.
        public let isOwn: Bool
        /// The Status the Tasks go to; nil when nothing happens to them.
        public let status: Status?

        public var id: StatusRuleEvent { event }
    }

    /// The target branch, where `*` stands for any characters; nil for every branch.
    public let branch: String?
    /// One for each event.
    public let outcomes: [Outcome]

    public var id: String { branch ?? "" }

    public subscript(event: StatusRuleEvent) -> Outcome? { outcomes.first { $0.event == event } }
}

/// What happens to the Tasks of a Project when their pull requests do.
public struct ListStatusRules: Query {
    public static let name = "list_status_rules"
    public static let summary = """
        List to which Status the Tasks of a Project go when something happens to the pull requests linked to them: \
        first the rules for every target branch, then those for single branches and patterns, the most specific first; \
        the most specific one with a rule of its own (isOwn) for the event decides. No status means that nothing \
        happens. With several pull requests the Task moves when the last one gets there. Commits follow the rules \
        for every branch: opened when they are pushed, merged when they reach the default branch.
        """
    public static let argumentDescriptions = ["projectKey": "The Project key (any case), e.g. ORG."]

    /// The Project key (any case).
    public var projectKey: String

    public init(projectKey: String) {
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [BranchStatusRules] {
        let state = context.state
        let project = try state.requireProject(withKey: projectKey).id
        let branches = [nil] + state.branchPatterns(of: project).map { Optional($0.text) }
        return branches.map { state.outcomes(on: $0, in: project) }
    }
}

/// Sets or removes one Status rule.
public struct SetStatusRule: Command {
    public static let name = "set_status_rule"
    public static let summary = """
        Set to which Status the Tasks of a Project go when something happens to the pull requests linked to them, for \
        every target branch or for one branch or pattern. By default they go to the first Started Status when a pull \
        request is opened and to the first Completed one when it is merged. Give either status or noAction; without \
        both the rule is removed, and the rule for every branch or the default counts again. It changes no Task now. \
        Returns the rules for that branch.
        """
    public static let argumentDescriptions = [
        "projectKey": "The Project key (any case), e.g. ORG.",
        "event": "What happens to the pull request.",
        "branch": """
            The branch the pull request goes into, e.g. main, or a pattern where * stands for any characters, e.g. \
            release/*; omit for every branch.
            """,
        "status": "The Status of the Project the Tasks go to, by name or id.",
        "noAction": "True when nothing shall happen to the Tasks."
    ]

    /// The Project key (any case).
    public var projectKey: String
    public var event: StatusRuleEvent
    public var branch: String?
    public var status: String?
    public var noAction: Bool?

    public init(
        projectKey: String, event: StatusRuleEvent, branch: String? = nil, status: String? = nil,
        noAction: Bool? = nil
    ) {
        self.projectKey = projectKey
        self.event = event
        self.branch = branch
        self.status = status
        self.noAction = noAction
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> BranchStatusRules {
        let project = try context.state.requireProject(withKey: projectKey)
        let branch = try branch.map(Self.validBranch)
        let isNoAction = noAction == true
        guard !isNoAction || status == nil else {
            throw .validation(field: "status", message: "Give either a Status or noAction, not both.")
        }
        let target = try status.map { name throws(CommandError) in
            try Self.status(named: name, of: project, in: context.state)
        }
        let rule = StatusRule(event, on: branch, in: project.id, status: target)
        context.state.statusRules[rule.id] = target != nil || isNoAction ? rule : nil
        return context.state.outcomes(on: branch, in: project.id)
    }

    private static func status(
        named text: String, of project: Project, in state: TrackerState
    ) throws(CommandError) -> Status {
        let own = state.statuses(of: project.id)
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let status = own.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })
            ?? own.first(where: { $0.id == UUID(uuidString: name) }) { return status }
        let names = own.map { "“\($0.name)”" }.joined(separator: ", ")
        throw .validation(
            field: "status", message: "Project \(project.key) has no Status “\(name)”. The Statuses are \(names).")
    }

    /// Git allows no spaces in the name of a branch.
    static func validBranch(_ text: String) throws(CommandError) -> String {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 255, !name.contains(where: \.isWhitespace) else {
            throw .validation(
                field: "branch",
                message: "Give the name of a branch without spaces, e.g. main, or a pattern such as release/*.")
        }
        return name
    }
}

/// Removes all rules of a Project for one branch or pattern.
public struct RemoveBranchStatusRules: Command {
    public static let name = "remove_branch_status_rules"
    public static let summary = """
        Remove all Status rules of a Project for one target branch or pattern, as list_status_rules names it. The \
        rules for every branch then count there too. Returns the rules that are left.
        """
    public static let argumentDescriptions = [
        "projectKey": "The Project key (any case), e.g. ORG.",
        "branch": "The branch or pattern, e.g. release/*."
    ]

    /// The Project key (any case).
    public var projectKey: String
    public var branch: String

    public init(projectKey: String, branch: String) {
        self.projectKey = projectKey
        self.branch = branch
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [BranchStatusRules] {
        let project = try context.state.requireProject(withKey: projectKey)
        let branch = try SetStatusRule.validBranch(branch)
        let rules = context.state.statusRules(of: project.id).filter { $0.branch == branch }
        guard !rules.isEmpty else { throw .notFound("A Status rule for “\(branch)” in Project \(project.key)") }
        for rule in rules { context.state.statusRules[rule.id] = nil }
        return try ListStatusRules(projectKey: projectKey).execute(in: &context)
    }
}

private extension TrackerState {
    func outcomes(on branch: String?, in project: Project.ID) -> BranchStatusRules {
        BranchStatusRules(branch: branch, outcomes: StatusRuleEvent.allCases.map { event in
            let own = statusRules[StatusRule.id(of: event, on: branch, in: project)]
            // A pattern is no branch, so what other patterns would add is left out.
            let status = own.map(status(of:)) ?? self.status(after: event, on: nil, in: project)
            return BranchStatusRules.Outcome(event: event, isOwn: own != nil, status: status)
        })
    }
}
