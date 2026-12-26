import Foundation
@testable import OrganaiserCore
import Testing

/// Changes from the database stay packed until someone needs them; the marks tell what they are about.
struct LoggedChangesTests {
    private let task = Task(
        id: UUID(), key: TaskKey(prefix: "T", number: 1), title: "Write", statusID: Status.defaults[0].id,
        createdAt: Date(timeIntervalSince1970: 1_800_000_000))

    private func changed(_ change: (inout Task) -> Void) -> RecordChange {
        var after = task
        change(&after)
        return RecordChange(before: .task(task), after: .task(after))
    }

    @Test func packedChangesComeBackAsTheyWere() throws {
        let short = [changed { $0.title = "Read" }]
        let long = (0..<20).map { number in changed { $0.description = "Something longer \(number)" } }
        for changes in [[], short, long] {
            let packed = try PackedChanges(changes)
            #expect(try packed.open() == changes)
            #expect(LoggedChanges(packed) == LoggedChanges(changes))
            #expect(LoggedChanges(packed).hashValue == LoggedChanges(changes).hashValue)
        }
    }

    @Test func marksTellWhatHappened() {
        let counter = TaskKeyCounter(prefix: "T", lastNumber: 1)
        let marks = LoggedChanges([
            RecordChange(before: nil, after: .task(task)), RecordChange(before: .task(task), after: nil),
            changed { $0.manualOrder = "a" }, changed { $0.parentID = UUID() },
            RecordChange(before: nil, after: .taskKeyCounter(counter))
        ]).marks

        #expect(marks.map(\.isAdded) == [true, false, false, false, true])
        #expect(marks.map(\.isRemoved) == [false, true, false, false, false])
        #expect(marks.map { $0.facts.contains(.reordered) } == [false, false, true, false, false])
        #expect(marks.map { $0.facts.contains(.parent) } == [false, false, false, true, false])
        #expect(marks.map(\.id) == [task.id, task.id, task.id, task.id, nil])
        #expect(marks.stored.withUnsafeBytes([ChangeMark].init(stored:)) == marks)
    }

    @Test func damagedMarksAreNotRead() throws {
        let stored = try PackedChanges([changed { $0.title = "Read" }]).marks.stored
        #expect(stored.dropLast().withUnsafeBytes([ChangeMark].init(stored:)) == nil)
        #expect(Data([3, 4] + "tusk".utf8 + [UInt8](repeating: 1, count: 16))
            .withUnsafeBytes([ChangeMark].init(stored:)) == nil)
    }

    /// Otherwise the entry would reach the other devices without its changes.
    @Test func anEntryWithDamagedChangesIsNotSentAnywhere() {
        let entry = ActivityEntry(
            id: UUID(), time: .now, actor: .user, commandName: "edit_task", arguments: "{}",
            logged: LoggedChanges(PackedChanges(marks: [], data: Data([0, 1, 2]))), eventChanges: [], relatedTasks: nil)

        #expect(entry.changes.isEmpty)
        #expect(throws: (any Error).self) { try JSONEncoder().encode(entry) }
    }
}
