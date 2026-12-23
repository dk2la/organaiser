/// The pull requests of the open Task.
extension TaskPageModel {
    /// Those still open first.
    public var pullRequests: [GitHubLink] { details?.links ?? [] }

    /// Call when the branch name of the open Task was copied: where its Project asks for that, the Task starts.
    public func branchNameWasCopied() async {
        guard let task = details?.task.id else { return }
        await run(StartTasksByBranchName(tasks: [task]))
    }

    /// Removes the link for good: the pull request is not linked again while it still names the Task.
    public func removePullRequest(_ link: GitHubLink) async {
        await run(RemoveGitHubLink(link: link.id))
    }
}
