import Foundation
import Synchronization

/// What queries work out from the Tracker data, kept until that changes. After every change the screens ask for many
/// views of the same data, and each needs all of this.
///
/// It does not hold the data: the caller gives the same data every time.
final class DerivedData: Sendable {
    private struct Values {
        var tree: TaskTree?
        var relationRoles: RelationRoles?
        var linkStates: [Task.ID: Set<GitHubLink.State>]?
        var sprints: SprintIndex?
        var usedSprints: Set<Sprint.ID>?
        var hasAllResults: Bool?
    }

    private let values = Mutex(Values())
    let searchTexts: SearchTexts

    /// `searchTexts` can be those of earlier data: they notice when a text changed.
    init(searchTexts: SearchTexts = SearchTexts()) { self.searchTexts = searchTexts }

    func tree(of state: TrackerState) -> TaskTree { value(\.tree) { TaskTree(state) } }

    func relationRoles(in state: TrackerState) -> RelationRoles {
        value(\.relationRoles) { RelationRoles(state) }
    }

    func linkStates(in state: TrackerState) -> [Task.ID: Set<GitHubLink.State>] {
        value(\.linkStates) { state.linkStates }
    }

    /// The sprints at `now`: they stay the same until one starts or ends.
    func sprints(of state: TrackerState, at now: Date) -> SprintIndex {
        values.withLock { values in
            if let known = values.sprints, known.validity.contains(now) { return known }
            let index = SprintIndex(state, now: now)
            (values.sprints, values.usedSprints, values.hasAllResults) = (index, nil, nil)
            return index
        }
    }

    /// The sprints that Tasks are in at `now`.
    func usedSprints(in state: TrackerState, at now: Date) -> Set<Sprint.ID> {
        let sprints = sprints(of: state, at: now)
        return value(\.usedSprints) { sprints.used(by: state.tasks.values.lazy.filter { !$0.isInTrash }) }
    }

    /// Whether the result of every sprint that is over at `now` is recorded.
    func hasAllResults(of state: TrackerState, at now: Date) -> Bool {
        let sprints = sprints(of: state, at: now)
        return value(\.hasAllResults) {
            var state = state
            return state.rollOverSprints(at: now, sprints: sprints).isEmpty
        }
    }

    private func value<Value: Sendable>(_ kept: WritableKeyPath<Values, Value?>, _ workOut: () -> Value) -> Value {
        values.withLock { values in
            if let known = values[keyPath: kept] { return known }
            let new = workOut()
            values[keyPath: kept] = new
            return new
        }
    }
}
