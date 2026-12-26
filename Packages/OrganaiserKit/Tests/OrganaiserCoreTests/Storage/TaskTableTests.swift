import Foundation
@testable import OrganaiserCore
import Testing

/// The table remembers what was written to it, and has to say the same as looking at every Task.
struct TaskTableTests {
    private static func task(_ number: Int, order: String? = nil) -> Task {
        Task(
            id: UUID(), key: TaskKey(prefix: "T", number: number), title: "Task \(number)", statusID: Status.backlog.id,
            createdAt: Date(timeIntervalSince1970: Double.random(in: 0...1_000)), manualOrder: order)
    }

    /// The order worked out from nothing.
    private static func order(of tasks: TaskTable) -> [Task.ID] {
        tasks.values.map(ManualOrder.init(of:)).sorted().map(\.id)
    }

    @Test func theOrderIsRightAfterEveryChange() {
        var tasks = TaskTable()
        var ids: [Task.ID] = []
        for step in 1...600 {
            switch Int.random(in: 0..<10) {
            case 0..<4:
                let task = Self.task(step)
                tasks[task.id] = task
                ids.append(task.id)
            case 4..<7:
                guard let id = ids.randomElement() else { continue }
                tasks[id]?.manualOrder = "SO\(Int.random(in: 100...999))"
            case 7:
                guard let id = ids.randomElement() else { continue }
                tasks[id] = nil
            case 8:
                guard let id = ids.randomElement() else { continue }
                tasks[id]?.title += "!"
            default: tasks.settle()
            }
            #expect(tasks.inManualOrder.map(\.id) == Self.order(of: tasks))
        }
    }

    @Test func itKnowsWhatChangedSinceAnEarlierOne() {
        let old = [Self.task(1), Self.task(2), Self.task(3)]
        var earlier = TaskTable(Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) }))
        earlier.settle()
        var later = earlier
        #expect(later.ids(changedSince: earlier).isEmpty)

        let new = Self.task(4)
        later[old[0].id]?.title = "Renamed"
        later[old[1].id] = nil
        later[new.id] = new

        #expect(later.ids(changedSince: earlier) == [old[0].id, old[1].id, new.id])
        #expect(earlier.ids(changedSince: later) == [old[0].id, old[1].id, new.id])
        #expect(later != earlier)
    }

    @Test func nothingIsMissedWhenOneWasSettledInBetween() {
        let old = [Self.task(1), Self.task(2)]
        var earlier = TaskTable(Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) }))
        earlier.settle()
        var later = earlier
        later[old[0].id]?.title = "Renamed"
        later.settle()

        #expect(later.ids(changedSince: earlier).contains(old[0].id))
        #expect(later != earlier)
    }

    @Test func tablesWithTheSameTasksAreEqualHoweverTheyWereMade() {
        let tasks = [Self.task(1), Self.task(2)]
        var one = TaskTable()
        for task in tasks { one[task.id] = task }
        one.settle()
        let other = TaskTable(Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) }))
        #expect(one == other)

        var back = one
        back[tasks[0].id]?.title = "Renamed"
        back[tasks[0].id]?.title = tasks[0].title
        #expect(back == one)
    }

    @Test func removingSomeLeavesTheOthersInOrder() {
        let tasks = (1...20).map { Self.task($0) }
        var table = TaskTable(Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0) }))
        table.settle()

        table.removeAll { $0.key.number.isMultiple(of: 2) }

        #expect(Set(table.keys) == Set(tasks.filter { !$0.key.number.isMultiple(of: 2) }.map(\.id)))
        #expect(table.inManualOrder.map(\.id) == Self.order(of: table))
    }
}
