/// Switches on or off that the issues of a connected repository become Tasks.
public struct SetIssueSync: Command {
    public static let name = "set_issue_sync"
    public static let summary = """
        Switch on or off that new issues of a connected repository on GitHub become Tasks of the Project, one way: \
        what changes on GitHub later (title, description, open or closed, labels, sub-issues, Comments) changes on the \
        Task, and nothing is ever written to GitHub. An edit of the Task stays until the same thing changes on GitHub. \
        One Project at a time takes the issues of a repository. Switching it off keeps the Tasks, which then no longer \
        follow GitHub.
        """
    public static let argumentDescriptions = [
        "projectKey": "The Project key (any case), e.g. ORG.",
        "repository": "The connected repository as owner/name, or its address on github.com.",
        "isOn": "Whether its new issues become Tasks.",
        "includesOlder": """
            Whether issues made before it was switched on become Tasks too, as long as they are open; omit to leave it \
            as it is, which is off at first.
            """
    ]

    /// The Project key (any case).
    public var projectKey: String
    public var repository: String
    public var isOn: Bool
    public var includesOlder: Bool?

    public init(projectKey: String, repository: String, isOn: Bool, includesOlder: Bool? = nil) {
        self.projectKey = projectKey
        self.repository = repository
        self.isOn = isOn
        self.includesOlder = includesOlder
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> ConnectedRepository {
        let project = try context.state.requireProject(withKey: projectKey)
        let name = try GitHubRepository.valid(repository)
        guard var connected = context.state.repositories[ConnectedRepository.id(of: name, in: project.id)] else {
            throw .notFound("The repository “\(repository)” of Project \(project.key)")
        }
        if isOn {
            let other = context.state.connectedRepositories(of: nil).first {
                $0.projectID != project.id && $0.issuesSince != nil && $0.gitHubRepository?.identity == name.identity
            }
            if let other = other.flatMap({ context.state.projects[$0.projectID] }) {
                throw .validation(field: "repository", message: """
                    The issues of \(name) already become Tasks of Project \(other.key) “\(other.name)”. Switch it off \
                    there first.
                    """)
            }
            connected.issuesSince = connected.issuesSince ?? context.now
            connected.includesOlderIssues = includesOlder ?? connected.includesOlderIssues
        } else {
            connected.issuesSince = nil
            connected.includesOlderIssues = nil
        }
        context.state.repositories[connected.id] = connected
        return connected
    }
}
