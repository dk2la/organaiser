import Foundation
import OrganaiserCore
import Testing

struct SearchTasksTests {
    @Test func tasksAreFoundByTextInTheirTitle() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Call the bank"), as: .user)

        let results = try await commands.execute(SearchTasks(text: "MILK"), as: .user)

        #expect(results.map(\.task.title) == ["Buy milk"])
    }

    @Test func tasksAreFoundByTextInTheirDescriptionIgnoringAccentsAndNeedingEveryWord() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Shopping"), as: .user)
        _ = try await commands.execute(EditTask(task: "T-1", description: "Milk and crème fraîche"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Milk the cow"), as: .user)

        #expect(try await titles(commands, "creme milk") == ["Shopping"])
        #expect(try await titles(commands, "milk cow") == ["Milk the cow"])
    }

    @Test func aTaskIsFoundByItsKeyInAnyCase() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "First"), as: .user)
        for number in 2...12 { _ = try await commands.execute(CreateTask(title: "Task \(number)"), as: .user) }

        #expect(try await titles(commands, "t-1") == ["First"])
        #expect(try await titles(commands, " T-12 ") == ["Task 12"])
    }

    @Test func aTaskIsFoundByAnEarlierKey() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Ship it"), as: .user)
        _ = try await commands.execute(MoveTaskToProject(task: "T-1", projectKey: "ORG"), as: .user)

        let results = try await commands.execute(SearchTasks(text: "t-1"), as: .user)

        #expect(results.map(\.task.key.description) == ["ORG-1"])
    }

    @Test func tasksCompletedMoreThanSevenDaysAgoAreFound() async throws {
        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let commands = CommandLayer(store: InMemoryTrackerStore(), calendar: InMemoryCalendarStore(), clock: clock)
        _ = try await commands.execute(CreateTask(title: "Renew passport"), as: .user)
        _ = try await commands.execute(MoveTask(task: "T-1", statusID: Status.done.id), as: .user)
        clock.advance(by: 30 * 24 * 60 * 60)

        let board = try await commands.execute(ListTasks(.board()), as: .user)
        #expect(board.groups.allSatisfy { $0.tasks.isEmpty })
        #expect(try await titles(commands, "passport") == ["Renew passport"])
    }

    @Test func aResultShowsTheTaskKeyTitleStatusAndProject() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Ship search", projectKey: "ORG"), as: .user)
        _ = try await commands.execute(MoveTask(task: "ORG-1", category: .started), as: .user)
        _ = try await commands.execute(CreateTask(title: "Ship snacks"), as: .user)

        let results = try await commands.execute(SearchTasks(text: "ship"), as: .user)

        let found = try #require(results.first { $0.task.title == "Ship search" })
        #expect(found.task.key.description == "ORG-1")
        #expect(found.status.name == "In Progress")
        #expect(found.project?.name == "Organaiser")
        #expect(results.first { $0.task.title == "Ship snacks" }?.project == nil)
    }

    @Test func keyMatchesComeFirstThenTheNewestTasks() async throws {
        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let commands = CommandLayer(store: InMemoryTrackerStore(), calendar: InMemoryCalendarStore(), clock: clock)
        _ = try await commands.execute(CreateTask(title: "Old"), as: .user)
        clock.advance(by: 60)
        _ = try await commands.execute(CreateTask(title: "Read T-1 again"), as: .user)
        clock.advance(by: 60)
        _ = try await commands.execute(CreateTask(title: "Follow up on T-1"), as: .user)

        let results = try await commands.execute(SearchTasks(text: "T-1"), as: .user)

        #expect(results.map(\.task.title) == ["Old", "Follow up on T-1", "Read T-1 again"])
    }

    @Test func ofEqualTasksTheOneChangedLastComesFirst() async throws {
        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        for title in ["Call Ann", "Call Ben", "Call Cid"] {
            clock.advance(by: 60)
            _ = try await commands.execute(CreateTask(title: title), as: .user)
        }
        clock.advance(by: 60)
        _ = try await commands.execute(SetTaskPriority(task: "T-1", priority: .high), as: .user)

        let results = try await commands.execute(SearchTasks(text: "call"), as: .user)

        #expect(results.map(\.task.title) == ["Call Ann", "Call Cid", "Call Ben"])
    }

    @Test func blankTextIsRefused() async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(SearchTasks(text: "  "), as: .user)
        }
        guard case .validation(let field, _) = error else {
            Issue.record("Unexpected error \(String(describing: error))")
            return
        }
        #expect(field == "text")
    }

    @Test func searchingLogsNothingAndIsAnAgentTool() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        _ = try await commands.execute(SearchTasks(text: "milk"), as: .agent(name: "Claude"))

        #expect(try await commands.execute(ListActivityLog(), as: .user).count == 1)
        #expect(CommandCatalog.all.contains { $0.name == "search_tasks" })
    }

    @Test func tasksInTrashAreNotFoundUntilRestored() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Ship search", projectKey: "ORG"), as: .user)
        let trashed = try await commands.execute(CreateTask(title: "Ship snacks"), as: .user)
        _ = try await commands.execute(DeleteTask(task: "T-1"), as: .user)

        #expect(try await titles(commands, "ship") == ["Ship search"])
        #expect(try await titles(commands, "T-1").isEmpty)

        _ = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)
        #expect(try await titles(commands, "ship").isEmpty)

        _ = try await commands.execute(RestoreFromTrash(item: trashed.id), as: .user)
        #expect(try await titles(commands, "ship") == ["Ship snacks"])
    }

    private func titles(_ commands: CommandLayer, _ text: String) async throws -> Set<String> {
        Set(try await commands.execute(SearchTasks(text: text), as: .user).map(\.task.title))
    }
}
