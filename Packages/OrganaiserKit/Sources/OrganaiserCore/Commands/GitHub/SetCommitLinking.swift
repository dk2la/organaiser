/// Switches linking the commits of a connected repository on or off.
public struct SetCommitLinking: Command {
    public static let name = "set_commit_linking"
    public static let summary = """
        Switch on or off that commits of a connected repository are linked to the Tasks they name after a word such as \
        Fixes or Part of; it is off at first. A Task then moves when a commit is pushed, and a word such as Fixes \
        completes it when the commit reaches the default branch. Only commits made after switching it on count. The \
        links made so far stay when it is switched off.
        """
    public static let argumentDescriptions = [
        "projectKey": "The Project key (any case), e.g. ORG.",
        "repository": "The connected repository as owner/name, or its address on github.com.",
        "isOn": "Whether its commits are linked."
    ]

    /// The Project key (any case).
    public var projectKey: String
    public var repository: String
    public var isOn: Bool

    public init(projectKey: String, repository: String, isOn: Bool) {
        self.projectKey = projectKey
        self.repository = repository
        self.isOn = isOn
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> ConnectedRepository {
        let project = try context.state.requireProject(withKey: projectKey)
        guard let name = GitHubRepository(repository),
              var connected = context.state.repositories[ConnectedRepository.id(of: name, in: project.id)] else {
            throw .notFound("The repository “\(repository)” of Project \(project.key)")
        }
        connected.commitsSince = isOn ? connected.commitsSince ?? context.now : nil
        context.state.repositories[connected.id] = connected
        return connected
    }
}
