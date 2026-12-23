/// The pull requests of the open Task.
extension TaskPageModel {
    /// Those still open first.
    public var pullRequests: [GitHubLink] { details?.links ?? [] }

    /// Removes the link for good: the pull request is not linked again while it still names the Task.
    public func removePullRequest(_ link: GitHubLink) async {
        await run(RemoveGitHubLink(link: link.id))
    }
}
