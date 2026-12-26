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
        var agentNames: [String]?
        var sprints: SprintIndex?
        var usedSprints: Set<Sprint.ID>?
        var rolledOver: Rollover?
        /// The last one that is known: until `rolledOver` is worked out that of earlier data.
        var lastRolledOver: RolledOver?
    }

    /// The data after the rollover.
    private enum Rollover {
        /// The same as before.
        case same
        case changed(TrackerState, DerivedData)
    }

    private let values: Mutex<Values>
    let searchTexts: SearchTexts

    init() {
        values = Mutex(Values())
        searchTexts = SearchTexts()
    }

    /// For data made from that of `earlier`: what still holds for it is taken over.
    init(after earlier: DerivedData) {
        // They notice when a text changed.
        searchTexts = earlier.searchTexts
        values = Mutex(Values(lastRolledOver: earlier.values.withLock(\.lastRolledOver)))
    }

    private init(rolledOver: RolledOver, searchTexts: SearchTexts) {
        self.searchTexts = searchTexts
        values = Mutex(Values(sprints: rolledOver.sprints, rolledOver: .same, lastRolledOver: rolledOver))
    }

    func tree(of state: TrackerState) -> TaskTree { value(\.tree) { TaskTree(state) } }

    func relationRoles(in state: TrackerState) -> RelationRoles {
        value(\.relationRoles) { RelationRoles(state) }
    }

    func linkStates(in state: TrackerState) -> [Task.ID: Set<GitHubLink.State>] {
        value(\.linkStates) { state.linkStates }
    }

    func agentNames(in state: TrackerState) -> [String] { value(\.agentNames) { state.agentNames } }

    /// The sprints at `now`: they stay the same until one starts or ends.
    func sprints(of state: TrackerState, at now: Date) -> SprintIndex {
        values.withLock { values in
            if let known = values.sprints, known.validity.contains(now) { return known }
            let sprints = state.sprints(at: now, known: values.lastRolledOver?.sprints)
            (values.sprints, values.usedSprints, values.rolledOver) = (sprints, nil, nil)
            return sprints
        }
    }

    /// The sprints that Tasks are in at `now`.
    func usedSprints(in state: TrackerState, at now: Date) -> Set<Sprint.ID> {
        let sprints = sprints(of: state, at: now)
        return value(\.usedSprints) { sprints.used(by: state.tasks.values.lazy.filter { !$0.isInTrash }) }
    }

    /// The data with the results of all sprints that are over at `now`, and what is worked out from that: `state` and
    /// this when none is missing.
    func rolledOver(_ state: TrackerState, at now: Date) -> (state: TrackerState, derived: DerivedData) {
        let sprints = sprints(of: state, at: now)  // Also forgets what was before a sprint ended.
        return values.withLock { values in
            switch values.rolledOver {
            case .same: return (state, self)
            case .changed(let state, let derived): return (state, derived)
            case nil: break
            }
            guard let after = state.rolledOver(at: now, since: values.lastRolledOver, sprints) else {
                (values.rolledOver, values.lastRolledOver) = (.same, RolledOver(state, sprints))
                return (state, self)
            }
            let derived = DerivedData(rolledOver: RolledOver(after.state, after.sprints), searchTexts: searchTexts)
            values.rolledOver = .changed(after.state, derived)
            return (after.state, derived)
        }
    }

    /// The last data that was rolled over: this data itself, or data it was made from.
    var lastRolledOver: RolledOver? { values.withLock(\.lastRolledOver) }

    private func value<Value: Sendable>(_ kept: WritableKeyPath<Values, Value?>, _ workOut: () -> Value) -> Value {
        values.withLock { values in
            if let known = values[keyPath: kept] { return known }
            let new = workOut()
            values[keyPath: kept] = new
            return new
        }
    }
}
