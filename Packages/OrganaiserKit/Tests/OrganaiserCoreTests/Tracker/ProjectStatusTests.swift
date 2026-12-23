import Foundation
import OrganaiserCore
import Testing

/// Each Project, and the Tasks without a Project, have their own set of Statuses.
struct ProjectStatusTests {
    private static let defaultNames = ["Backlog", "To Do", "In Progress", "Done", "Canceled"]

    /// Projects ORG and WORK.
    private func commandsWithProjects() async throws -> CommandLayer {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        return commands
    }

    @Test func aNewProjectStartsWithTheDefaultStatusesWhateverTheOtherSetsHave() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(RenameStatus(statusID: Status.toDo.id, name: "Next"), as: .user)

        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK", starterTasks: ["Plan"]), as: .user)

        #expect(try await commands.statusNames("work") == Self.defaultNames)
        #expect(try await commands.statuses("WORK").map(\.category) == StatusCategory.allCases)
        #expect(try await commands.board("WORK") == ["Backlog": ["Plan"]])
        #expect(try await commands.lastEntry().summary == "Created Project WORK “Work”, Created Task WORK-1 “Plan”")
    }

    @Test func undoingANewProjectRemovesItsStatuses() async throws {
        let store = InMemoryTrackerStore()
        let commands = makeCommandLayer(store: store)
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)

        try await commands.execute(UndoChange(entryID: try await commands.lastEntry().id), as: .user)

        #expect(try await store.load().filter { $0.id.kind == .status }.count == 5)
        #expect(try await commands.lastEntry().summary == "Undo: removed Project WORK “Work”")
    }

    @Test func statusChangesStayInTheSetOfTheirProject() async throws {
        let commands = try await commandsWithProjects()

        let review = try await commands.execute(
            CreateStatus(name: "Review", category: .started, position: 0, projectKey: "org"), as: .user)
        _ = try await commands.execute(
            RenameStatus(statusID: try await commands.status("To Do", in: "ORG").id, name: "Next"), as: .user)
        #expect(try await commands.statusNames("ORG")
            == ["Backlog", "Next", "Review", "In Progress", "Done", "Canceled"])
        let moved = try await commands.execute(MoveStatus(statusID: review.id, position: 1), as: .user)
        #expect(moved.map(\.name) == ["Backlog", "Next", "In Progress", "Review", "Done", "Canceled"])
        _ = try await commands.execute(SetStatusCategory(statusID: review.id, category: .unstarted), as: .user)
        #expect(try await commands.statusNames("ORG")
            == ["Backlog", "Next", "Review", "In Progress", "Done", "Canceled"])
        try await commands.execute(DeleteStatus(statusID: review.id), as: .user)

        #expect(try await commands.statusNames("ORG") == ["Backlog", "Next", "In Progress", "Done", "Canceled"])
        #expect(try await commands.statusNames("WORK") == Self.defaultNames)
        #expect(try await commands.statusNames() == Self.defaultNames)
    }

    @Test func namesAreUniqueOnlyWithinOneSet() async throws {
        let commands = try await commandsWithProjects()
        _ = try await commands.execute(
            CreateStatus(name: "Review", category: .started, projectKey: "ORG"), as: .user)

        _ = try await commands.execute(
            CreateStatus(name: "Review", category: .started, projectKey: "WORK"), as: .user)
        _ = try await commands.execute(CreateStatus(name: "Review", category: .started), as: .user)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(
                CreateStatus(name: "review", category: .started, projectKey: "ORG"), as: .user)
        }
        #expect(error?.field == "name")
    }

    @Test func theOnlyStatusOfACategoryInItsSetCannotBeDeleted() async throws {
        let commands = try await commandsWithProjects()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(
                DeleteStatus(statusID: try await commands.status("Done", in: "ORG").id), as: .user)
        }

        #expect(error == .onlyStatusInCategory(name: "Done", category: .completed))
    }

    // MARK: Tasks use the Statuses of their own set

    @Test func aTaskCannotBeCreatedInOrMovedToAStatusOfAnotherSet() async throws {
        let commands = try await commandsWithProjects()
        _ = try await commands.execute(CreateTask(title: "Sketch", projectKey: "ORG"), as: .user)
        let foreign = try await commands.status("Done", in: "WORK")

        let moving = await #expect(throws: CommandError.self) {
            try await commands.execute(MoveTask(task: "ORG-1", statusID: foreign.id), as: .user)
        }
        let creating = await #expect(throws: CommandError.self) {
            try await commands.execute(CreateTask(title: "Buy milk", statusID: foreign.id), as: .user)
        }

        #expect(moving?.field == "statusID")
        #expect(moving?.localizedDescription.contains("list_statuses and projectKey ORG") == true)
        #expect(creating?.field == "statusID")
        #expect(try await commands.statusName(of: "ORG-1") == "Backlog")
    }

    @Test func aTaskMovesToTheFirstStatusOfACategoryInItsOwnSet() async throws {
        let commands = try await commandsWithProjects()
        let doing = try await commands.execute(
            CreateStatus(name: "Doing", category: .started, position: 0, projectKey: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Sketch", projectKey: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        let sketch = try await commands.execute(MoveTask(task: "ORG-1", category: .started), as: .user)
        _ = try await commands.execute(MoveTask(task: "T-1", category: .completed), as: .user)

        #expect(sketch.statusID == doing.id)
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).task.doneAt != nil)
        #expect(try await commands.statusName(of: "T-1") == "Done")
    }

    @Test func aTaskAlreadyInTheCategoryStaysInItsStatus() async throws {
        let commands = try await commandsWithProjects()
        let review = try await commands.execute(
            CreateStatus(name: "Review", category: .started, projectKey: "ORG"), as: .user)
        _ = try await commands.execute(
            CreateTask(title: "Sketch", projectKey: "ORG", statusID: review.id), as: .user)

        let task = try await commands.execute(MoveTask(task: "ORG-1", category: .started), as: .user)

        #expect(task.statusID == review.id)
    }

    @Test func movingNeedsAStatusOrACategory() async throws {
        let commands = try await commandsWithProjects()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        var move = MoveTask(task: "T-1", category: .started)
        move.statusID = Status.done.id
        let both = move
        move.statusID = nil
        move.category = nil

        for invalid in [both, move] {
            let error = await #expect(throws: CommandError.self) { try await commands.execute(invalid, as: .user) }
            #expect(error?.field == "statusID")
        }
    }

    @Test func deletingAStatusMovesOnlyTheTasksOfItsProject() async throws {
        let commands = try await commandsWithProjects()
        let review = try await commands.execute(
            CreateStatus(name: "Review", category: .started, projectKey: "ORG"), as: .user)
        _ = try await commands.execute(
            CreateTask(title: "Sketch", projectKey: "ORG", statusID: review.id), as: .user)

        try await commands.execute(DeleteStatus(statusID: review.id), as: .user)

        #expect(try await commands.statusName(of: "ORG-1") == "In Progress")
    }

    // MARK: Moving to another Project

    @Test(arguments: [
        // The same name and category in the target.
        ("Review", StatusCategory.started, "Review"),
        // The same name in another category does not count, and neither does a name the target lacks.
        ("Checking", .started, "In Progress"), ("Later", .unstarted, "To Do")
    ])
    func aTaskMovedToAnotherProjectKeepsItsStatusOrItsCategory(
        name: String, category: StatusCategory, expected: String
    ) async throws {
        let commands = try await commandsWithProjects()
        _ = try await commands.execute(CreateStatus(name: "review", category: .started, projectKey: "WORK"), as: .user)
        _ = try await commands.execute(
            CreateStatus(name: "Checking", category: .unstarted, projectKey: "WORK"), as: .user)
        let status = try await commands.execute(
            CreateStatus(name: name, category: category, projectKey: "ORG"), as: .user)
        _ = try await commands.execute(
            CreateTask(title: "Sketch", projectKey: "ORG", statusID: status.id), as: .user)

        _ = try await commands.execute(MoveTaskToProject(task: "ORG-1", projectKey: "WORK"), as: .user)

        #expect(try await commands.statusName(of: "WORK-1").lowercased() == expected.lowercased())
    }

    @Test func aClosedTaskKeepsItsClosingTimeWhenItMovesOutOfItsProject() async throws {
        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Ship", projectKey: "ORG"), as: .user)
        let done = try await commands.execute(MoveTask(task: "ORG-1", category: .completed), as: .user)
        clock.advance(by: 3600)

        let loose = try await commands.execute(MoveTaskToProject(task: "ORG-1", projectKey: nil), as: .user)

        #expect(loose.statusID == Status.done.id)
        #expect(loose.doneAt == done.doneAt)
        try await commands.execute(UndoChange(entryID: try await commands.lastEntry().id), as: .user)
        #expect(try await commands.execute(GetTask(task: "ORG-1"), as: .user).task == done)
    }

    // MARK: Trash

    @Test func aProjectKeepsItsStatusesInTrashWhereTheyCannotBeChanged() async throws {
        let commands = try await commandsWithProjects()
        let review = try await commands.execute(
            CreateStatus(name: "Review", category: .started, projectKey: "ORG"), as: .user)
        _ = try await commands.execute(
            CreateTask(title: "Sketch", projectKey: "ORG", statusID: review.id), as: .user)
        let project = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)

        await #expect(throws: CommandError.inTrash("Project ORG “Organaiser”")) {
            try await commands.execute(RenameStatus(statusID: review.id, name: "Check"), as: .user)
        }
        _ = try await commands.execute(RestoreFromTrash(item: project.id), as: .user)

        #expect(try await commands.statusName(of: "ORG-1") == "Review")
    }

    @Test func deletingAProjectPermanentlyDeletesItsStatusesAndUndoBringsThemBack() async throws {
        let store = InMemoryTrackerStore()
        let commands = makeCommandLayer(store: store)
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        let review = try await commands.execute(
            CreateStatus(name: "Review", category: .started, projectKey: "ORG"), as: .user)
        _ = try await commands.execute(
            CreateTask(title: "Sketch", projectKey: "ORG", statusID: review.id), as: .user)
        let project = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)

        _ = try await commands.execute(DeleteFromTrash(item: project.id), as: .user)

        #expect(try await store.load().filter { $0.id.kind == .status }.count == 5)
        let entry = try await commands.lastEntry()
        #expect(!entry.summary.contains("Status"))
        try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        _ = try await commands.execute(RestoreFromTrash(item: project.id), as: .user)
        #expect(try await commands.statusName(of: "ORG-1") == "Review")
        #expect(try await commands.statuses("ORG").count == 6)
    }

    // MARK: The board

    @Test func theBoardOfOneProjectHasItsStatusesAndTheBoardOfAllHasTheCategories() async throws {
        let commands = try await commandsWithProjects()
        let review = try await commands.execute(
            CreateStatus(name: "Review", category: .started, projectKey: "ORG"), as: .user)
        _ = try await commands.execute(
            CreateTask(title: "Sketch", projectKey: "ORG", statusID: review.id), as: .user)
        _ = try await commands.execute(CreateTask(title: "Report", projectKey: "WORK"), as: .user)
        _ = try await commands.execute(MoveTask(task: "WORK-1", category: .started), as: .user)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        let one = try await commands.execute(ListTasks(.board(.project("ORG"))), as: .user)
        let all = try await commands.execute(ListTasks(.board()), as: .user)

        #expect(one.groups.map(\.name) == ["Backlog", "To Do", "In Progress", "Review", "Done", "Canceled"])
        #expect(one.groups[3].tasks.map(\.title) == ["Sketch"])
        #expect(all.groups.map(\.name) == ["Backlog", "Unstarted", "Started", "Completed", "Canceled"])
        #expect(all.groups.allSatisfy { all.status(of: $0) == nil })
        #expect(all.groups.map { $0.tasks.map(\.title) } == [["Buy milk"], [], ["Report", "Sketch"], [], []])
        let sketch = try #require(all.groups[2].tasks.last)
        #expect(all.status(of: sketch) == review)
        #expect(all.statuses(for: sketch) == (try await commands.statuses("ORG")))
        #expect(all.groups.map { all.category(of: $0) } == [.backlog, .unstarted, .started, .completed, .canceled])
    }
}
