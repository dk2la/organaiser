import Foundation

/// A link between two Tasks: one blocks the other, they are related, or one is a duplicate of the other.
///
/// It is a record of its own. Its id is worked out from the kind and both Tasks, so two devices that make the same
/// one end up with one record. One of its Tasks may be missing for a while, when the Relation syncs first; it is
/// then in no list.
public struct Relation: Identifiable, Hashable, Codable, Sendable {
    /// The raw values are stored: never change them.
    public enum Kind: String, Hashable, Codable, Sendable, CaseIterable {
        /// `taskID` blocks `otherTaskID`.
        case blocks
        /// The same in both directions.
        case related
        /// `taskID` is a duplicate of `otherTaskID`.
        case duplicate
    }

    public let id: UUID
    public let kind: Kind
    public let taskID: Task.ID
    public let otherTaskID: Task.ID
    /// Of a duplicate: the Status `taskID` was in before, and returns to when the Relation is removed.
    public var previousStatusID: Status.ID?

    public init(_ kind: Kind, from task: Task.ID, to other: Task.ID, previousStatusID: Status.ID? = nil) {
        let isSwapped = kind == .related && other.uuidString < task.uuidString
        self.kind = kind
        taskID = isSwapped ? other : task
        otherTaskID = isSwapped ? task : other
        id = UUID(derivedFrom: [kind.number, taskID, otherTaskID])
        self.previousStatusID = previousStatusID
    }

    /// The Relation of the same kind the other way round.
    var reversed: Relation { Relation(kind, from: otherTaskID, to: taskID) }

    /// What the Relation is for `task`, and the Task at its other end; nil when it is not between `task` and another.
    func end(for task: Task.ID) -> (kind: TaskRelation.Kind, other: Task.ID)? {
        switch task {
        case taskID:
            let kind: TaskRelation.Kind = switch kind {
            case .blocks: .blocks
            case .related: .related
            case .duplicate: .duplicateOf
            }
            return (kind, otherTaskID)
        case otherTaskID:
            let kind: TaskRelation.Kind = switch kind {
            case .blocks: .blockedBy
            case .related: .related
            case .duplicate: .duplicatedBy
            }
            return (kind, taskID)
        default: return nil
        }
    }

    /// The Relation in words, e.g. "T-1 blocks T-2". `key` gives the Task keys that are known.
    func text(key: (Task.ID) -> TaskKey?) -> String {
        func name(_ task: Task.ID) -> String { key(task)?.description ?? "a deleted Task" }
        let verb = switch kind {
        case .blocks: "blocks"
        case .related: "is related to"
        case .duplicate: "is a duplicate of"
        }
        return "\(name(taskID)) \(verb) \(name(otherTaskID))"
    }
}

private extension Relation.Kind {
    /// Its part in the id of a Relation. Stored ids depend on it: never change it.
    var number: UUID {
        let number: UInt8 = switch self {
        case .blocks: 1
        case .related: 2
        case .duplicate: 3
        }
        return UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, number))
    }
}

/// A Relation seen from one of its Tasks, with the Task at the other end.
public struct TaskRelation: Identifiable, Hashable, Codable, Sendable {
    /// What the other Task is to this one, in the order lists show it.
    public enum Kind: String, Hashable, Codable, Sendable, CaseIterable, ArgumentSchemaProviding {
        case blockedBy
        case blocks
        case duplicateOf
        case duplicatedBy
        case related

        /// To put before a Task key, e.g. "blocked by".
        public var name: String {
            switch self {
            case .blockedBy: "blocked by"
            case .blocks: "blocks"
            case .duplicateOf: "duplicate of"
            case .duplicatedBy: "duplicated by"
            case .related: "related to"
            }
        }

        /// The Relation between `task` and `other` that this means for `task`.
        func relation(of task: Task.ID, with other: Task.ID) -> Relation {
            switch self {
            case .blockedBy: Relation(.blocks, from: other, to: task)
            case .blocks: Relation(.blocks, from: task, to: other)
            case .duplicateOf: Relation(.duplicate, from: task, to: other)
            case .duplicatedBy: Relation(.duplicate, from: other, to: task)
            case .related: Relation(.related, from: task, to: other)
            }
        }
    }

    public let id: Relation.ID
    public var kind: Kind
    /// The other Task.
    public var taskID: Task.ID
    public var key: TaskKey
    public var title: String
    public var status: Status
}
