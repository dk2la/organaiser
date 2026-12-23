import Foundation
@testable import OrganaiserCore
import Testing

/// What the Activity log remembers about its entries is the same as when it is worked out anew.
struct LastChangesTests {
    private static let task = Task(
        id: UUID(), key: TaskKey(prefix: "T", number: 1), title: "One", statusID: Status.backlog.id, createdAt: day(0))

    private func entry(hour: Int, id: UUID = UUID(), change: (inout Task) -> Void) -> ActivityEntry {
        var after = Self.task
        change(&after)
        return ActivityEntry(
            id: id, time: day(0, hour: hour), actor: .user, commandName: "test", arguments: "{}",
            changes: [RecordChange(before: .task(Self.task), after: .task(after))])
    }

    private func renamed(_ hour: Int, id: UUID = UUID()) -> ActivityEntry {
        entry(hour: hour, id: id) { $0.title = "Renamed" }
    }

    @Test func theLastChangeStaysKnownAsEntriesComeAndGo() {
        var log = ActivityLog([renamed(10)])
        func expect(_ hour: Int?, line: Int = #line) {
            #expect(log.lastChanges[Self.task.id] == hour.map { day(0, hour: $0) }, "line \(line)")
            #expect(log.lastChanges == ActivityLog(log.entries).lastChanges, "line \(line)")
        }
        expect(10)
        let own = renamed(12)
        log.append(own)
        expect(12)
        // From another device: one that happened before, then a later one.
        log.insert([renamed(9), renamed(11)])
        expect(12)
        log.insert([renamed(14)])
        expect(14)
        log.append(entry(hour: 15) { $0.manualOrder = "x" })
        expect(14)
        // The same entry again, with another time.
        log.insert([renamed(13, id: own.id)])
        #expect(log.entries.map(\.time) == [9, 10, 11, 13, 14, 15].map { day(0, hour: $0) })
        for (index, hour) in [(4, 13), (3, 11), (2, 10)] {
            log.remove(log.entries[index].id)
            expect(hour)
        }
        for entry in log.entries { log.remove(entry.id) }
        expect(nil)
    }
}
