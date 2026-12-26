/// A dictionary that remembers what changed in it since it was last saved, so that only that is written.
struct TrackedValues<Key: Hashable & Sendable, Value: Sendable>: ExpressibleByDictionaryLiteral, Sequence, Sendable {
    private var stored: [Key: Value]
    /// The keys whose values were set or removed since; nil when all of it is new.
    private(set) var changed: Set<Key>?

    init(dictionaryLiteral elements: (Key, Value)...) {
        stored = Dictionary(uniqueKeysWithValues: elements)
    }

    /// `isSaved`: whether these are the values in the file.
    init(_ values: [Key: Value], isSaved: Bool) {
        stored = values
        changed = isSaved ? [] : nil
    }

    /// Everything as it is now is in the file.
    mutating func markSaved() { changed = [] }

    var all: [Key: Value] { stored }
    var keys: Dictionary<Key, Value>.Keys { stored.keys }
    var values: Dictionary<Key, Value>.Values { stored.values }
    var count: Int { stored.count }
    var isEmpty: Bool { stored.isEmpty }

    subscript(key: Key) -> Value? {
        get { stored[key] }
        set {
            // Taking away what is not there changes nothing.
            if newValue == nil, stored[key] == nil { return }
            stored[key] = newValue
            changed?.insert(key)
        }
    }

    mutating func removeAll(where shouldRemove: (Key, Value) -> Bool) {
        for key in stored.filter({ shouldRemove($0.key, $0.value) }).keys { self[key] = nil }
    }

    func makeIterator() -> Dictionary<Key, Value>.Iterator { stored.makeIterator() }
}

/// What changed does not count: two with the same values are the same.
extension TrackedValues: Equatable where Value: Equatable {
    static func == (lhs: TrackedValues, rhs: TrackedValues) -> Bool { lhs.stored == rhs.stored }
}
