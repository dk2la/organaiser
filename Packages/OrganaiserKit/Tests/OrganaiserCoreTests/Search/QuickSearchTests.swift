import Foundation
import OrganaiserCore
import Testing

/// Which Tasks the command palette finds, and in which order.
struct QuickSearchTests {
    private let bed = ViewTestbed()

    private func search(_ text: String, limit: Int = 20) async throws -> QuickSearchResult {
        try await bed.commands.execute(QuickSearch(text: text, limit: limit), as: .user)
    }

    private func titles(_ text: String) async throws -> [String] {
        try await search(text).others.map(\.task.title)
    }

    // MARK: Keys

    @Test func aTaskKeyFindsItsTaskInAnyCaseAndLayout() async throws {
        _ = try await bed.project("Organaiser", "ORG")
        try await bed.task("Ship it", in: "ORG")
        for text in ["ORG-1", " org-1 ", "щкп-1", "ЩКП-1"] {
            let found = try await search(text)
            #expect(found.withKey?.task.title == "Ship it", "\(text)")
            #expect(found.others.isEmpty)
        }
    }

    @Test func anEarlierKeyFindsTheTaskUnlessAnotherOneHasItNow() async throws {
        _ = try await bed.project("Organaiser", "ORG")
        let moved = try await bed.task("Moved")
        _ = try await bed.commands.execute(MoveTaskToProject(task: moved, projectKey: "ORG"), as: .user)
        #expect(try await search("t-1").withKey?.task.title == "Moved")
        #expect(try await search("org-1").withKey?.task.title == "Moved")
    }

    @Test func theStartOfAKeyOrItsNumberFindsTasksToo() async throws {
        for number in 1...12 { try await bed.task("Task no. \(number)") }
        let found = try await search("t-1")
        #expect(found.withKey?.task.title == "Task no. 1")
        #expect(found.others.map(\.task.title) == ["Task no. 12", "Task no. 11", "Task no. 10"])
        // The one with the number, then the one that has it in its title is the same Task.
        #expect(try await titles("7") == ["Task no. 7"])
    }

    @Test func aTaskInTrashIsNotFound() async throws {
        let task = try await bed.task("Gone")
        _ = try await bed.commands.execute(DeleteTask(task: task), as: .user)
        #expect(try await search("T-1").withKey == nil)
        #expect(try await titles("gone").isEmpty)
    }

    // MARK: Text

    @Test func titlesThatBeginWithTheTextComeFirstAndDescriptionsLast() async throws {
        try await bed.task("Other", description: "about a plan")
        try await bed.task("Airplane")
        try await bed.task("The big plan")
        try await bed.task("Plan the week")
        #expect(try await titles("plan") == ["Plan the week", "The big plan", "Airplane", "Other"])
    }

    @Test func openTasksComeBeforeClosedOnesAndNewerBeforeOlder() async throws {
        try await bed.task("Call Ann")
        try await bed.task("Call Ben")
        try await bed.task("Call Cid", category: .completed)
        #expect(try await titles("call") == ["Call Ben", "Call Ann", "Call Cid"])
    }

    @Test func ofEqualTasksTheOneChangedLastComesFirst() async throws {
        let ann = try await bed.task("Call Ann")
        try await bed.task("Call Ben")
        try await bed.task("Call Cid")
        bed.clock.advance(by: 60)
        _ = try await bed.commands.execute(SetTaskPriority(task: ann, priority: .high), as: .user)
        #expect(try await titles("call") == ["Call Ann", "Call Cid", "Call Ben"])

        // A new place in the Manual order says nothing about the Task.
        bed.clock.advance(by: 60)
        _ = try await bed.commands.execute(ReorderTasks(["T-2"], to: .bottom), as: .user)
        #expect(try await titles("call") == ["Call Ann", "Call Cid", "Call Ben"])
    }

    @Test func tasksChangedAtTheSameMomentAreInTheOrderOfTheirKeys() async throws {
        let titles = (1...12).map { "Call \($0)" }
        _ = try await bed.commands.execute(CreateTasks(titles.map { NewTask(title: $0) }), as: .user)
        #expect(try await self.titles("call") == titles)
        let found = try await bed.commands.execute(SearchTasks(text: "call"), as: .user)
        #expect(found.map(\.task.title) == titles)
    }

    @Test func everyWordMustFitInAnyOrder() async throws {
        try await bed.task("Buy milk", description: "at the market")
        try await bed.task("Buy bread")
        #expect(try await titles("milk buy") == ["Buy milk"])
        #expect(try await titles("market buy") == ["Buy milk"])
    }

    @Test func aTextTypedWithTheRussianLayoutMeansLatinLettersOrItself() async throws {
        try await bed.task("Buy milk")
        try await bed.task("Купить молоко")
        #expect(try await titles("ьшдл") == ["Buy milk"])
        #expect(try await titles("моло") == ["Купить молоко"])
    }

    @Test func atMostSoManyAreFoundAndNoneForAnEmptyText() async throws {
        for number in 1...5 { try await bed.task("Task \(number)") }
        #expect(try await search("task", limit: 2).others.map(\.task.title) == ["Task 5", "Task 4"])
        #expect(try await search("  ").others.isEmpty)
    }

    /// In a debug build on a busy Mac a search takes 0.05 to 0.3 seconds; in the app far less. The limit catches a
    /// step that compares the Tasks with each other.
    @Test func aSearchAmongFiveThousandTasksIsFast() async throws {
        let start = day(-400)
        let tasks = (1...5_000).map {
            TrackerRecord.task(Task(
                id: UUID(), key: TaskKey(prefix: "T", number: $0), title: "Task number \($0)",
                statusID: Status.defaults[$0 % 3].id, createdAt: start.addingTimeInterval(Double($0)),
                description: String(repeating: "Some text. ", count: 20)))
        }
        let log = (0..<20_000).map { number in
            let task = tasks[number % tasks.count]
            return TrackerRecord.activityEntry(ActivityEntry(
                id: UUID(), time: start.addingTimeInterval(Double(10_000 + number)), actor: .user,
                commandName: "update_tasks", arguments: "{}", changes: [RecordChange(before: nil, after: task)]))
        }
        let commands = CommandLayer(
            store: InMemoryTrackerStore(records: Status.defaults.map(TrackerRecord.status) + tasks + log),
            clock: bed.clock)
        _ = try await commands.execute(ListProjects(), as: .user)  // Loads the data.
        for text in ["t", "text", "t-499", "еуче"] {
            var fastest = Duration.seconds(1_000)
            for _ in 0..<5 where fastest >= .seconds(1) {
                let clock = ContinuousClock()
                let start = clock.now
                let found = try await commands.execute(QuickSearch(text: text, limit: 20), as: .user)
                fastest = min(fastest, start.duration(to: clock.now))
                #expect(!found.others.isEmpty)
            }
            print("volume: search for \(text) \(fastest)")
            #expect(fastest < .seconds(1), "\(text)")
        }
    }
}
