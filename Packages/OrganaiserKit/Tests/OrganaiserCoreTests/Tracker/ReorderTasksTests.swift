import Foundation
import OrganaiserCore
import Testing

/// `reorder_tasks` and the Manual order it changes: one order for the whole Tracker.
struct ReorderTasksTests {
    private func tracker(_ titles: String...) async throws -> ViewTestbed {
        let bed = ViewTestbed()
        for title in titles { try await bed.task(title) }
        return bed
    }

    @Test func aTaskGoesBetweenTwoOthers() async throws {
        let bed = try await tracker("A", "B", "C", "D")

        try await bed.reorder(ReorderTasks(["T-4"], after: "T-1", before: "T-2"))
        #expect(try await bed.order() == ["A", "D", "B", "C"])
        try await bed.reorder(ReorderTasks(["T-1"], after: "T-2"))
        #expect(try await bed.order() == ["D", "B", "A", "C"])
        try await bed.reorder(ReorderTasks(["T-3"], before: "T-4"))
        #expect(try await bed.order() == ["C", "D", "B", "A"])
    }

    @Test func aTaskGoesToTheTopOrTheBottom() async throws {
        let bed = try await tracker("A", "B", "C")

        try await bed.reorder(ReorderTasks(["T-2"], to: .top))
        #expect(try await bed.order() == ["B", "A", "C"])
        try await bed.reorder(ReorderTasks(["T-3"], to: .top))
        #expect(try await bed.order() == ["C", "B", "A"])
        try await bed.reorder(ReorderTasks(["T-2"], to: .bottom))
        #expect(try await bed.order() == ["C", "A", "B"])
    }

    @Test func newTasksGoToTheEndAlsoAfterATaskMovedThere() async throws {
        let bed = try await tracker("A", "B")
        try await bed.reorder(ReorderTasks(["T-1"], to: .bottom))

        // Without the clock moving: several Tasks can be created at the same moment.
        _ = try await bed.commands.execute(
            CreateTasks([NewTask(title: "C"), NewTask(title: "D"), NewTask(title: "E")]), as: .user)
        _ = try await bed.commands.execute(
            CreateProject(name: "Work", key: "WORK", starterTasks: ["F", "G"]), as: .user)
        try await bed.task("H")

        #expect(try await bed.order() == ["B", "A", "C", "D", "E", "F", "G", "H"])
    }

    @Test func aNewTaskGoesToTheEndAlsoWhenTheClockWasSetBack() async throws {
        let bed = try await tracker("A", "B")
        bed.clock.advance(by: -3_600)
        try await bed.task("C")

        #expect(try await bed.order() == ["A", "B", "C"])
    }

    @Test func severalTasksKeepTheirOrderWhereverTheyGo() async throws {
        let bed = try await tracker("A", "B", "C", "D", "E")

        // The order they are given in, say the order they were selected in, does not count.
        try await bed.reorder(ReorderTasks(["T-5", "T-1", "T-4"], after: "T-2"))
        #expect(try await bed.order() == ["B", "A", "D", "E", "C"])
        try await bed.reorder(ReorderTasks(["T-3", "T-4"], to: .top))
        #expect(try await bed.order() == ["D", "C", "B", "A", "E"])
        try await bed.reorder(ReorderTasks(["T-1", "T-4"], to: .bottom))
        #expect(try await bed.order() == ["C", "B", "E", "D", "A"])
        try await bed.reorder(ReorderTasks(["T-5", "T-1"], before: "T-3"))
        #expect(try await bed.order() == ["E", "A", "C", "B", "D"])
    }

    @Test func onlyTheMovedTaskIsWritten() async throws {
        let bed = try await tracker("A", "B", "C")
        try await bed.reorder(ReorderTasks(["T-3"], after: "T-1", before: "T-2"))

        let entry = try await bed.commands.lastEntry()
        #expect(entry.changes.count == 1)
        #expect(entry.summary == "Reordered Task T-3 “C”")
    }

    @Test func aTaskThatIsThereAlreadyIsNotChanged() async throws {
        let bed = try await tracker("A", "B", "C")
        let before = try await bed.commands.lastEntry()

        try await bed.reorder(ReorderTasks(["T-1"], to: .top))
        try await bed.reorder(ReorderTasks(["T-2", "T-3"], to: .bottom))
        try await bed.reorder(ReorderTasks(["T-2"], after: "T-1", before: "T-3"))

        #expect(try await bed.commands.lastEntry().id == before.id)
    }

    @Test func aReorderIsUndoable() async throws {
        let bed = try await tracker("A", "B", "C")
        try await bed.reorder(ReorderTasks(["T-3", "T-2"], to: .top))
        #expect(try await bed.order() == ["B", "C", "A"])

        try await bed.commands.execute(UndoChange(entryID: try await bed.commands.lastEntry().id), as: .user)

        #expect(try await bed.order() == ["A", "B", "C"])
    }

    @Test func aReorderDoesNotCountAsAnUpdate() async throws {
        let bed = try await tracker("A", "B", "C")
        bed.clock.advance(by: 60)
        try await bed.reorder(ReorderTasks(["T-1"], after: "T-2"))
        let updated = ViewQuery(ordering: .updated)
        #expect(try await bed.view(updated).groups[0].tasks.map(\.title) == ["C", "B", "A"])

        try await bed.commands.execute(UndoChange(entryID: try await bed.commands.lastEntry().id), as: .user)

        #expect(try await bed.view(updated).groups[0].tasks.map(\.title) == ["C", "B", "A"])
    }

    @Test func theOrderIsTheSameInEveryView() async throws {
        let bed = ViewTestbed()
        _ = try await bed.project("Work", "WORK")
        try await bed.task("A", in: "WORK", priority: .high)
        try await bed.task("B", priority: .high)
        try await bed.task("C", in: "WORK", priority: .high)
        try await bed.reorder(ReorderTasks(["WORK-2"], before: "WORK-1"))

        #expect(try await bed.order() == ["C", "A", "B"])
        #expect(try await bed.titles(.project("WORK")) == ["C", "A"])
        #expect(try await bed.view(ViewQuery(ordering: .priority)).groups[0].tasks.map(\.title) == ["C", "A", "B"])
        let project = try await bed.commands.execute(GetProject(projectKey: "WORK"), as: .user)
        #expect(project.tasks.map(\.title) == ["C", "A"])
    }

    // MARK: Mistakes

    @Test func thePlaceHasToMakeSense() async throws {
        let bed = try await tracker("A", "B", "C")
        for command in [
            ReorderTasks([], to: .top),
            ReorderTasks(["T-1"], after: "T-1"),
            ReorderTasks(["T-1"], after: "T-3", before: "T-2"),
            ReorderTasks(["T-1"], after: nil, before: nil)
        ] {
            await #expect { try await bed.reorder(command) } throws: { error in
                if case .validation = error as? CommandError { true } else { false }
            }
        }
        await #expect(throws: CommandError.self) { try await bed.reorder(ReorderTasks(["T-1"], after: "T-9")) }
        await #expect(throws: CommandError.item(
            path: "tasks[1]", name: "T-1", error: .validation(field: "tasks", message: "Give each Task once."))
        ) { try await bed.reorder(ReorderTasks(["T-1", "T-1"], to: .top)) }
        #expect(try await bed.order() == ["A", "B", "C"])
    }

    // MARK: Many insertions

    /// A Task dropped at the same spot again and again, from either side, and next to each new neighbour.
    @Test(arguments: [("T-1", "T-2"), ("T-1", nil), (nil, "T-2")] as [(String?, String?)])
    func thePlacesStayShort(after: String?, before: String?) async throws {
        let bed = try await tracker("A", "B")
        var expected: [String] = []
        for number in 0..<400 {
            let title = "\(number)"
            let key = try await bed.commands.execute(CreateTask(title: title), as: .user).key.description
            try await bed.reorder(ReorderTasks([key], after: after, before: after == nil ? before : nil))
            if after == nil { expected.append(title) } else { expected.insert(title, at: 0) }
        }

        let tasks = try await bed.view().groups[0].tasks
        #expect(tasks.map(\.title) == ["A"] + expected + ["B"])
        #expect(tasks.compactMap(\.manualOrder).map(\.count).max() ?? 0 <= 24)
    }

    /// Hundreds of moves of one to three Tasks to random places, against the same moves in a plain list.
    @Test func anyMovesInARowGiveTheExpectedOrder() async throws {
        let bed = ViewTestbed()
        var expected = (1...12).map { "T-\($0)" }
        for key in expected { try await bed.task(key) }
        var random = SeededGenerator(state: 97)

        for _ in 0..<300 {
            let count = Int.random(in: 1...3, using: &random)
            let moved = Set(expected.shuffled(using: &random).prefix(count))
            let block = expected.filter(moved.contains)
            expected.removeAll(where: moved.contains)
            let index = Int.random(in: 0...expected.count, using: &random)
            let after = index > 0 ? expected[index - 1] : nil
            let before = index < expected.count ? expected[index] : nil
            let command = switch (after, before, Int.random(in: 0...2, using: &random)) {
            case (nil, _, 0): ReorderTasks(Array(moved), to: .top)
            case (_, nil, 0): ReorderTasks(Array(moved), to: .bottom)
            case (_?, _?, 1): ReorderTasks(Array(moved), after: after)
            case (_?, _?, 2): ReorderTasks(Array(moved), before: before)
            default: ReorderTasks(Array(moved), after: after, before: before)
            }
            try await bed.reorder(command)
            expected.insert(contentsOf: block, at: index)
            try #require(try await bed.order() == expected)
        }

        let tasks = try await bed.view().groups[0].tasks
        #expect(tasks.compactMap(\.manualOrder).map(\.count).max() ?? 0 <= 40)
    }
}

/// The same random numbers on every run.
private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 29)
    }
}

extension ViewTestbed {
    func reorder(_ command: ReorderTasks) async throws {
        _ = try await commands.execute(command, as: .user)
    }

    /// The titles of all open Tasks in Manual order.
    func order() async throws -> [String] {
        try await view().groups.flatMap(\.tasks).map(\.title)
    }
}
