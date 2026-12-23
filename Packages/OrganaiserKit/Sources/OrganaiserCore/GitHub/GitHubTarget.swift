import Foundation

/// A repository to read, with the connections it is read for. A repository that is connected under two names, because
/// it was renamed in between, is one target.
struct GitHubTarget: Sendable {
    /// The name to read it under.
    let name: GitHubRepository
    let connections: [ConnectedRepository]

    /// Those that mean the repository GitHub has under the name now; `id` is nil while that is not known.
    func connections(to id: Int?) -> [ConnectedRepository] { connections.filter { $0.isConnected(to: id) } }
}

extension ConnectedRepository {
    /// Whether it means the repository with GitHub's `id`. Before the first read it means whichever has the name.
    func isConnected(to id: Int?) -> Bool { gitHubID == nil || id == nil || gitHubID == id }

    /// Whether both read the same repository, as far as is known.
    func isSameRepository(as other: ConnectedRepository) -> Bool {
        if let gitHubID, let otherID = other.gitHubID { return gitHubID == otherID }
        return repository.lowercased() == other.repository.lowercased()
    }
}

extension TrackerState {
    /// The connected repositories, each once, whatever its spelling and however many Projects have it.
    var gitHubTargets: [GitHubTarget] {
        let byName = Dictionary(grouping: connectedRepositories(of: nil).filter { $0.gitHubRepository != nil }) {
            $0.repository.lowercased()
        }
        // The connection made last knows best which repository has the name, and which name a repository has.
        let names = byName.compactMap { identity, same in
            same.max { ($0.connectedAt, $0.id.uuidString) < ($1.connectedAt, $1.id.uuidString) }
                .map { (identity: identity, latest: $0, all: same) }
        }.sorted { ($0.latest.connectedAt, $0.identity) > ($1.latest.connectedAt, $1.identity) }

        var nameOfID: [Int: String] = [:]
        var read: [(identity: String, latest: ConnectedRepository)] = []
        for name in names {
            if name.all.allSatisfy({ $0.gitHubID.map { nameOfID[$0] != nil } ?? false }) { continue }
            read.append((name.identity, name.latest))
            if let id = name.latest.gitHubID, nameOfID[id] == nil { nameOfID[id] = name.identity }
        }
        let connections = Dictionary(grouping: names.flatMap(\.all)) { connection in
            connection.gitHubID.flatMap { nameOfID[$0] } ?? connection.repository.lowercased()
        }
        return read.compactMap { identity, latest in
            guard let name = latest.gitHubRepository, let own = connections[identity] else { return nil }
            return GitHubTarget(name: name, connections: own)
        }.sorted { $0.name.identity < $1.name.identity }
    }

    /// Remembers which repositories the connections are to, for those that were read for the first time.
    /// `ids` are GitHub's, by `GitHubRepository.identity`.
    mutating func noteRepositoryIDs(_ ids: [String: Int]) {
        for (id, connection) in repositories where connection.gitHubID == nil {
            if let found = ids[connection.repository.lowercased()] { repositories[id]?.gitHubID = found }
        }
    }

    /// After an undo: which repository a connection is to is no change to take back.
    mutating func keepRepositoryIDs(of earlier: TrackerState) {
        for (id, connection) in repositories where connection.gitHubID == nil {
            repositories[id]?.gitHubID = earlier.repositories[id]?.gitHubID
        }
    }
}

extension TrackerRecord {
    /// The record without the id of a connected repository, which is noted when it is read, and is no change of it.
    var withoutRepositoryID: TrackerRecord {
        guard case .repository(var connection) = self else { return self }
        connection.gitHubID = nil
        return .repository(connection)
    }
}

extension RecordChange {
    /// Whether it only notes which repository a connection is to.
    var onlyNotesRepositoryID: Bool {
        guard let before = before?.repository, let after = after?.repository, before != after else { return false }
        return TrackerRecord.repository(before).withoutRepositoryID
            == TrackerRecord.repository(after).withoutRepositoryID
    }
}
