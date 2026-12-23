import Foundation

/// How reading a repository goes, for the settings of its Project. It stays on the Mac that reads.
public struct GitHubRepositoryStatus: Hashable, Codable, Sendable {
    /// The repository as `owner/name`.
    public var repository: String
    /// When it was last read without an error, also when nothing had changed.
    public var readAt: Date?
    /// Why the last try failed, in words for the user; nil when it worked.
    public var problem: String?
    /// Whether a new token would help.
    public var needsToken: Bool
    /// When it is tried again, after a problem.
    public var nextTry: Date?
}

extension GitHubReader {
    /// GitHub's ids of the repositories that were read, by `GitHubRepository.identity`.
    var ids: [String: Int] {
        repositories.filter { $0.value.readAt != nil || $0.value.twin != nil }.compactMapValues(\.gitHubID)
    }

    /// How reading each of these goes.
    func status(of connections: [ConnectedRepository]) async -> [GitHubRepositoryStatus] {
        var result: [GitHubRepositoryStatus] = []
        for connection in connections { result.append(await status(of: connection)) }
        return result
    }

    private func status(of connection: ConnectedRepository) async -> GitHubRepositoryStatus {
        var status = GitHubRepositoryStatus(repository: connection.repository, needsToken: false)
        guard let known = known(for: connection) else { return status }
        status.readAt = known.readAt
        guard connection.isConnected(to: known.gitHubID) else {
            status.readAt = nil
            status.problem = GitHubError.repositoryReplaced(known.name).localizedDescription
            return status
        }
        let parts = [Part(schedule: known.schedule, problem: known.problem), known.issues, known.comments]
        if let failed = parts.first(where: { $0.problem != nil }), let problem = failed.problem {
            status.problem = problem.message
            status.needsToken = problem.needsToken
            status.nextTry = failed.schedule.nextPoll
        } else if let other = await work.problem(of: known.name) {
            let problem = Problem(other.error)
            status.problem = problem.message
            status.needsToken = problem.needsToken
            status.nextTry = other.nextTry
        }
        return status
    }

    /// What is known of the repository of a connection, which may be read under another name.
    private func known(for connection: ConnectedRepository) -> Repository? {
        let identity = connection.repository.lowercased()
        if let id = connection.gitHubID, !wanted.contains(identity) || repositories[identity]?.gitHubID != id,
           let same = wanted.sorted().compactMap({ repositories[$0] }).first(where: {
               $0.gitHubID == id && $0.twin == nil
           }) { return same }
        guard let known = repositories[identity] else { return nil }
        return known.twin.flatMap { repositories[$0] } ?? known
    }
}
