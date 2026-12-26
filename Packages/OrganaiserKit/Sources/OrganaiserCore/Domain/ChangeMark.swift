import Foundation

/// What a change in the Activity log was about, without the records themselves: enough to tell which entries are worth
/// a closer look. Most questions to the log are about one Task or a few kinds of records, and the records before and
/// after thousands of changes are by far the largest part of the data.
struct ChangeMark: Hashable, Sendable {
    struct Facts: OptionSet, Hashable, Sendable {
        let rawValue: UInt8

        /// There was a record before the change, and after it.
        static let before = Facts(rawValue: 1)
        static let after = Facts(rawValue: 2)
        /// A Task only moved in the Manual order.
        static let reordered = Facts(rawValue: 4)
        /// A Task got or lost its parent.
        static let parent = Facts(rawValue: 8)
    }

    let kind: TrackerRecordID.Kind
    /// nil for a Task key counter, which has a prefix instead.
    let id: UUID?
    let facts: Facts

    var isAdded: Bool { !facts.contains(.before) }
    var isRemoved: Bool { !facts.contains(.after) }

    init(kind: TrackerRecordID.Kind, id: UUID?, facts: Facts) {
        self.kind = kind
        self.id = id
        self.facts = facts
    }

    /// nil for a change without a record, which nothing makes.
    init?(_ change: RecordChange) {
        guard let record = change.after ?? change.before else { return nil }
        let id = record.id
        var facts: Facts = []
        if change.before != nil { facts.insert(.before) }
        if change.after != nil { facts.insert(.after) }
        if record.id.kind == .task {
            let (before, after) = (change.before?.task, change.after?.task)
            if let before, let after, before.reorderedOnly(to: after) { facts.insert(.reordered) }
            if before?.parentID != after?.parentID { facts.insert(.parent) }
        }
        self.init(kind: id.kind, id: UUID(uuidString: id.name), facts: facts)
    }
}

// MARK: - Stored form

extension [ChangeMark] {
    /// For each mark the facts, the length and the text of the kind, and the 16 bytes of the id (zeros for none).
    var stored: Data {
        var data = Data()
        for mark in self {
            let kind = [UInt8](mark.kind.rawValue.utf8)
            data.append(contentsOf: [mark.facts.rawValue, UInt8(kind.count)] + kind)
            Swift.withUnsafeBytes(of: (mark.id ?? Self.noID).uuid) { data.append(contentsOf: $0) }
        }
        return data
    }

    /// nil when `data` is not what `stored` makes, or has a kind of record that this version does not know.
    init?(stored data: UnsafeRawBufferPointer) {
        self = []
        var place = 0
        while place < data.count {
            guard place + 2 <= data.count else { return nil }
            let facts = ChangeMark.Facts(rawValue: data[place])
            let kindEnd = place + 2 + Int(data[place + 1])
            guard kindEnd + 16 <= data.count,
                  let kind = String(bytes: data[(place + 2)..<kindEnd], encoding: .utf8)
                    .flatMap(TrackerRecordID.Kind.init) else { return nil }
            let id = UUID(uuid: data.loadUnaligned(fromByteOffset: kindEnd, as: uuid_t.self))
            append(ChangeMark(kind: kind, id: id == Self.noID ? nil : id, facts: facts))
            place = kindEnd + 16
        }
    }

    private static var noID: UUID { UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)) }
}
