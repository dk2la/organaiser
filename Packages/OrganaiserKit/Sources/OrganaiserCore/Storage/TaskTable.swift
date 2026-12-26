import Foundation

/// The Tasks by id, used like a dictionary. There are thousands of them and a change is to one or a few, so it also
/// remembers which ones were written and what the Manual order was before: then nothing has to go through all of them
/// to find what a command changed or where a Task goes.
public struct TaskTable: Sequence, Sendable {
    private var stored: [Task.ID: Task]
    /// Which Tasks were written since `settle`. With the same `base` two tables are equal but for these.
    private var written: Set<Task.ID>
    private var base = Base()
    /// What it was before the last `settle`.
    private var earlier: Version?
    /// The Manual order at `settle`.
    private var settledOrder: [ManualOrder] = []

    fileprivate final class Base: Sendable {}

    /// What a table contained at one moment, to ask later what changed since. It does not hold the Tasks.
    struct Version: Sendable {
        fileprivate let base: Base
        fileprivate let written: Set<Task.ID>
    }

    var version: Version { Version(base: base, written: written) }

    init(_ tasks: [Task.ID: Task] = [:]) {
        stored = tasks
        written = Set(tasks.keys)
    }

    /// Call when a change is complete: what is written from now on belongs to the next one.
    mutating func settle() {
        guard !written.isEmpty else { return }
        settledOrder = inManualOrder
        earlier = version
        written = []
        base = Base()
    }

    // MARK: Reading

    public var keys: Dictionary<Task.ID, Task>.Keys { stored.keys }
    public var values: Dictionary<Task.ID, Task>.Values { stored.values }
    public var count: Int { stored.count }
    public var isEmpty: Bool { stored.isEmpty }

    public func makeIterator() -> Dictionary<Task.ID, Task>.Iterator { stored.makeIterator() }

    func compactMapValues<Value>(_ transform: (Task) -> Value?) -> [Task.ID: Value] {
        stored.compactMapValues(transform)
    }

    /// The places of all Tasks in the Manual order, first to last.
    var inManualOrder: [ManualOrder] {
        guard !written.isEmpty else { return settledOrder }
        let moved = written.compactMap { stored[$0].map(ManualOrder.init(of:)) }.sorted()
        guard !settledOrder.isEmpty else { return moved }
        var result: [ManualOrder] = []
        result.reserveCapacity(stored.count)
        var next = moved[...]
        for place in settledOrder where !written.contains(place.id) {
            while let first = next.first, first < place { result.append(next.removeFirst()) }
            result.append(place)
        }
        return result + next
    }

    /// The Tasks that may be different from those in `earlier`: all of them when neither was made from the other.
    func ids(changedSince earlier: TaskTable) -> Set<Task.ID> {
        base === earlier.base ? written.union(earlier.written) : Set(stored.keys).union(earlier.stored.keys)
    }

    /// The Tasks that may be different from those in `version`; nil when nobody remembers, after more than one
    /// `settle`.
    func ids(changedSince version: Version) -> Set<Task.ID>? {
        if base === version.base { return written.union(version.written) }
        guard let earlier, earlier.base === version.base else { return nil }
        return written.union(earlier.written).union(version.written)
    }

    // MARK: Writing

    public internal(set) subscript(id: Task.ID) -> Task? {
        get { stored[id] }
        set {
            stored[id] = newValue
            written.insert(id)
        }
    }

    mutating func removeAll(where shouldRemove: (Task) -> Bool) {
        for task in stored.values.filter(shouldRemove) { self[task.id] = nil }
    }
}

/// How two tables came about makes no difference.
extension TaskTable: Equatable {
    public static func == (lhs: TaskTable, rhs: TaskTable) -> Bool {
        lhs.ids(changedSince: rhs).allSatisfy { lhs.stored[$0] == rhs.stored[$0] }
    }
}
