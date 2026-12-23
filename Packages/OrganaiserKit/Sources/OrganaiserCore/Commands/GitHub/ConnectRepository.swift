/// Connects a Project to a repository on GitHub.
public struct ConnectRepository: Command {
    public static let name = "connect_repository"
    public static let summary = """
        Connect a Project to a repository on GitHub, so that its pull requests are linked to the Tasks they name, \
        also to Tasks of other Projects. A Project can have several. The Mac app reads them with the user's GitHub \
        token, which the user adds in the settings of the Project; no command shows or takes it. One that is \
        connected already stays as it is.
        """
    public static let argumentDescriptions = [
        "projectKey": "The Project key (any case), e.g. ORG.",
        "repository": "The repository as owner/name, or its address on github.com."
    ]

    /// The Project key (any case).
    public var projectKey: String
    public var repository: String

    public init(projectKey: String, repository: String) {
        self.projectKey = projectKey
        self.repository = repository
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> ConnectedRepository {
        let project = try context.state.requireProject(withKey: projectKey)
        let name = try GitHubRepository.valid(repository)
        let connected = ConnectedRepository(name, to: project.id, at: context.now)
        if let existing = context.state.repositories[connected.id] { return existing }
        context.state.repositories[connected.id] = connected
        return connected
    }
}

/// Disconnects a Project from a repository. The links made so far stay.
public struct DisconnectRepository: Command {
    public static let name = "disconnect_repository"
    public static let summary = """
        Disconnect a Project from a repository on GitHub. The links made so far stay and no longer change, unless \
        another Project is connected to the same repository. Returns the repositories the Project still has.
        """
    public static let argumentDescriptions = ConnectRepository.argumentDescriptions

    /// The Project key (any case).
    public var projectKey: String
    public var repository: String

    public init(projectKey: String, repository: String) {
        self.projectKey = projectKey
        self.repository = repository
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [ConnectedRepository] {
        let project = try context.state.requireProject(withKey: projectKey)
        let id = ConnectedRepository.id(of: try .valid(repository), in: project.id)
        guard context.state.repositories.removeValue(forKey: id) != nil else {
            throw .notFound("The repository “\(repository)” of Project \(project.key)")
        }
        return context.state.connectedRepositories(of: project.id)
    }
}

/// The repositories that Projects are connected to.
public struct ListRepositories: Query {
    public static let name = "list_repositories"
    public static let summary = """
        List the repositories on GitHub that a Project is connected to, or those of all Projects. refresh_github tells \
        whether they can be read. issuesSince is there when new issues become Tasks (set_issue_sync).
        """
    public static let argumentDescriptions = [
        "projectKey": "The Project key (any case); omit for the repositories of all Projects."
    ]

    /// The Project key (any case).
    public var projectKey: String?

    public init(projectKey: String? = nil) {
        self.projectKey = projectKey
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> [ConnectedRepository] {
        let state = context.state
        let project = try projectKey.map { key throws(CommandError) in try state.requireProject(withKey: key) }
        return state.connectedRepositories(of: project?.id)
    }
}

extension GitHubRepository {
    static func valid(_ text: String) throws(CommandError) -> GitHubRepository {
        guard let name = GitHubRepository(text) else {
            throw .validation(
                field: "repository", message: "Give the repository as owner/name, or its address on github.com.")
        }
        return name
    }
}
