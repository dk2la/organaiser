import Foundation
import OrganaiserCore
import Testing

/// What the Tracker shows, read from the model the way the screen does.
@MainActor
struct TrackerModelTests {
    private let bed = ViewTestbed()
    private let tracker: TrackerModel

    init() {
        tracker = TrackerModel(commands: bed.commands)
    }

    @Test func aFreshStartOpensTodayAsAList() async throws {
        try await bed.task("Renew passport", deadline: .december(13))
        try await bed.task("Some day")
        await tracker.refresh()
        #expect(tracker.view == .today)
        #expect(tracker.outline == ["Overdue: Renew passport"])
    }
    @Test func eachViewShowsItsTasks() async throws {
        let work = try await bed.project("Work", "WORK")
        try await bed.task("Write report", in: "WORK")
        try await bed.task("Buy milk")
        #expect(await outline(of: .allTasks) == ["Backlog: Write report, Buy milk"])
        #expect(await outline(of: .withoutProject) == ["Backlog: Buy milk"])
        #expect(await outline(of: .project(work.id)) == ["Backlog: Write report"])
        #expect(tracker.projects == [work])
    }

    @Test func aListStartsWithWhatIsUnderWayAndABoardFollowsTheWork() async throws {
        for category in StatusCategory.allCases where category != .canceled {
            try await bed.task(category.name, category: category)
        }
        #expect(await outline(of: .withoutProject)
            == ["In Progress: Started", "To Do: Unstarted", "Backlog: Backlog", "Done: Completed"])
        tracker.switchLayout()
        await tracker.refresh()
        #expect(tracker.outline == [
            "Backlog: Backlog", "To Do: Unstarted", "In Progress: Started", "Done: Completed", "Canceled: "
        ])
    }

    @Test func theOptionsOfTheViewDecideWhatItShows() async throws {
        try await bed.task("Low", priority: .low)
        try await bed.task("Urgent", priority: .urgent)
        tracker.open(.allTasks)
        let before = tracker.request
        let priority = try #require(tracker.options.groupings.first { $0.name == "Priority" })
        tracker.options.select(grouping: priority)
        #expect(tracker.request != before)
        await tracker.refresh()
        #expect(tracker.outline == ["Urgent: Urgent", "Low: Low"])
    }

    @Test func theSidebarCountsTodayInEveryView() async throws {
        try await bed.task("Call the bank", planned: .december(14))
        try await bed.task("Some day")
        await tracker.refresh()
        #expect(tracker.todayCount == 1)
        try await bed.task("Pay rent", deadline: .december(14))
        _ = await outline(of: .allTasks)
        #expect(tracker.todayCount == 2)
    }

    @Test func todayMovesWithTheDay() async throws {
        try await bed.task("Pack", planned: .december(15))
        await tracker.refresh()
        #expect(tracker.outline.isEmpty)
        bed.clock.advance(by: 24 * 60 * 60)
        await tracker.refresh()
        #expect(tracker.outline == ["Planned for today: Pack"])
    }

    @Test func changesMadeElsewhereShowUpByThemselves() async throws {
        await tracker.refresh()
        let following = _Concurrency.Task { await tracker.followUpdates() }
        defer { following.cancel() }
        try await _Concurrency.Task.sleep(for: .milliseconds(50))
        try await bed.task("From an Agent", planned: .december(14))
        for _ in 0..<100 where tracker.outline.isEmpty {
            try await _Concurrency.Task.sleep(for: .milliseconds(20))
        }
        #expect(tracker.outline == ["Planned for today: From an Agent"])
    }

    @Test func aMessageTakesThePlaceOfAnEmptyListButNotOfABoardThatTakesTasks() async {
        #expect(!tracker.showsEmptyState)  // Not loaded yet.
        for view in [TrackerViewID.today, .allTasks] {
            _ = await outline(of: view)
            #expect(tracker.showsEmptyState)
            tracker.switchLayout()
            await tracker.refresh()
            #expect(tracker.showsEmptyState == (view == .today))
        }
    }

    // MARK: Keeping the place

    @Test func eachViewKeepsItsLayoutAndScrollPosition() async {
        tracker.open(.allTasks)
        tracker.switchLayout()
        tracker.rememberScroll(300, of: tracker.place)
        tracker.rememberScroll(120, of: tracker.place, column: "status:1")

        tracker.open(.today)
        #expect(tracker.place.layout == .list)
        #expect(tracker.scrollOffset() == 0)

        tracker.open(.allTasks)
        #expect(tracker.place.layout == .board)
        #expect(tracker.scrollOffset() == 300)
        #expect(tracker.scrollOffset(ofColumn: "status:1") == 120)
        tracker.switchLayout()
        #expect(tracker.scrollOffset() == 0)
    }

    @Test func aViewShownBeforeIsThereAtOnce() async throws {
        try await bed.task("Buy milk")
        _ = await outline(of: .allTasks)
        tracker.open(.today)
        tracker.open(.allTasks)
        #expect(tracker.outline == ["Backlog: Buy milk"])
    }

    @Test func openingAViewClosesTheTaskAndTheSearch() {
        let task = UUID()
        tracker.open(task: task)
        #expect(tracker.openTask == task)
        tracker.search.text = "milk"
        tracker.open(.allTasks)
        #expect(tracker.openTask == nil)
        #expect(!tracker.search.isSearching)
    }

    @Test func aProjectStaysOpenWhenItsKeyChangesAndTodayOpensWhenItIsDeleted() async throws {
        let work = try await bed.project("Work", "WORK")
        _ = await outline(of: .project(work.id))
        _ = try await bed.commands.execute(ChangeProjectKey(projectKey: "WORK", newKey: "JOB"), as: .user)
        await tracker.refresh()
        #expect(tracker.view == .project(work.id))
        _ = try await bed.commands.execute(DeleteProject(projectKey: "JOB"), as: .user)
        await tracker.refresh()
        #expect(tracker.view == .today)
    }

    // MARK: Opening a Task by its key

    @Test func aTaskOpensByItsKeyOrAnEarlierOne() async throws {
        let id = try await bed.task("Buy milk")
        await tracker.openTask(withKey: " t-1 ")
        #expect(tracker.openTask?.uuidString == id)
        await tracker.openTask(withKey: "T-9")
        #expect(tracker.errorMessage == "No Task has the key “T-9”.")
    }

    // MARK: Changing Tasks

    @Test func droppingATaskOnAStatusMovesItToTheTopThere() async throws {
        let work = try await bed.project("Work", "WORK")
        try await bed.task("First", in: "WORK", category: .started)
        let dragged = try await bed.task("Second", in: "WORK")
        tracker.open(.project(work.id))
        tracker.switchLayout()
        await tracker.refresh()

        await tracker.drop([try #require(UUID(uuidString: dragged))], on: try group("In Progress"))
        #expect(try group("In Progress").tasks.map(\.title) == ["Second", "First"])
        #expect(try group("Backlog").tasks.isEmpty)
    }

    @Test func droppingOnACategoryUsesTheFirstStatusOfTheTasksOwnSet() async throws {
        _ = try await bed.project("Work", "WORK")
        let dragged = try await bed.task("Write report", in: "WORK")
        tracker.open(.allTasks)
        tracker.switchLayout()
        await tracker.refresh()

        await tracker.drop([try #require(UUID(uuidString: dragged))], on: try group("Unstarted"))
        let task = try #require(try group("Unstarted").tasks.first)
        #expect(tracker.result?.status(of: task)?.name == "To Do")
        #expect(tracker.result?.status(of: task)?.projectID == task.projectID)
    }

    @Test func groupsOfTodayTakeNoDrop() async throws {
        let task = try await bed.task("Pay rent", deadline: .december(13))
        try await bed.task("Call", planned: .december(14))
        await tracker.refresh()
        let planned = try group("Planned for today")
        #expect(!tracker.acceptsDrop(on: planned))
        await tracker.drop([try #require(UUID(uuidString: task))], on: planned)
        #expect(tracker.outline == ["Overdue: Pay rent", "Planned for today: Call"])
    }

    @Test func droppingOnAPriorityOrOnNoneSetsIt() async throws {
        let task = try #require(UUID(uuidString: try await bed.task("Low", priority: .low)))
        try await bed.task("Urgent", priority: .urgent)
        try await bed.task("Other")
        tracker.open(.allTasks)
        tracker.options.select(grouping: try #require(tracker.options.groupings.first { $0.name == "Priority" }))
        await tracker.refresh()

        await tracker.drop([task], on: try group("Urgent"))
        #expect(try group("Urgent").tasks.map(\.title).sorted() == ["Low", "Urgent"])
        await tracker.drop([task], on: try group("No priority"))
        #expect(try group("No priority").tasks.map(\.title).sorted() == ["Low", "Other"])
    }

    @Test func aLabelGroupAddsItsLabelToDroppedAndNewTasks() async throws {
        for name in ["Bug", "Idea"] { _ = try await bed.commands.execute(CreateLabel(name: name), as: .user) }
        let task = try #require(UUID(uuidString: try await bed.task("Crash")))
        for (title, label) in [("Old bug", "Bug"), ("Old idea", "Idea")] {
            _ = try await bed.commands.execute(CreateTask(title: title, labels: [label]), as: .user)
        }
        tracker.open(.allTasks)
        tracker.options.select(grouping: try #require(tracker.options.groupings.first { $0.name == "Label" }))
        await tracker.refresh()

        await tracker.drop([task], on: try group("Bug"))
        await tracker.drop([task], on: try group("Idea"))
        #expect(try group("Bug").tasks.map(\.title).sorted() == ["Crash", "Old bug"])
        #expect(try group("Idea").tasks.map(\.title).sorted() == ["Crash", "Old idea"])
        tracker.startNewTask(in: try group("Bug"))
        tracker.newTask?.title = "New bug"
        await tracker.createTask()
        #expect(try group("Bug").tasks.map(\.title).sorted() == ["Crash", "New bug", "Old bug"])
    }

    @Test func aTaskMovesToAnotherStatusOrToTrash() async throws {
        let task = try #require(UUID(uuidString: try await bed.task("Buy milk")))
        _ = await outline(of: .allTasks)
        let done = try #require(tracker.result?.statuses.first { $0.category == .completed })
        await tracker.move(task, to: done.id)
        #expect(tracker.outline == ["Done: Buy milk"])
        await tracker.moveToTrash(task)
        #expect(tracker.outline.isEmpty)
    }

    // MARK: Creating a Task

    @Test func aNewTaskGoesIntoTheOpenProjectsBacklog() async throws {
        let work = try await bed.project("Work", "WORK")
        tracker.open(.project(work.id))
        tracker.switchLayout()
        await tracker.refresh()
        tracker.startNewTask()
        #expect(tracker.newTaskGroup == tracker.result?.newTaskGroupID)
        #expect(tracker.newTask?.prompt == "New Task in Backlog")

        tracker.newTask?.title = "Write report"
        await tracker.createTask()
        #expect(try group("Backlog").tasks.map(\.key.description) == ["WORK-1"])
        // The field stays, empty, for the next Task.
        #expect(tracker.newTask?.title == "")
        tracker.cancelNewTask()
        #expect(tracker.newTask == nil)
    }

    @Test func aNewTaskTakesTheValueOfItsGroup() async throws {
        let work = try await bed.project("Work", "WORK")
        try await bed.task("First", in: "WORK", category: .started)
        _ = await outline(of: .project(work.id))
        try await create("Second", in: "In Progress")
        #expect(try group("In Progress").tasks.map(\.title).sorted() == ["First", "Second"])

        tracker.options.select(grouping: try #require(tracker.options.groupings.first { $0.name == "Priority" }))
        try await bed.task("Urgent", in: "WORK", priority: .urgent)
        await tracker.refresh()
        try await create("Also urgent", in: "Urgent")
        #expect(try group("Urgent").tasks.map(\.title) == ["Urgent", "Also urgent"])
    }

    @Test func aNewTaskInTodayShowsUpThere() async throws {
        try await bed.task("Renew passport", deadline: .december(13))
        try await bed.task("Pay rent", deadline: .december(14))
        await tracker.refresh()
        #expect(!tracker.canCreateTask(in: try group("Overdue")))
        try await create("Call the bank", in: "Due today")
        tracker.startNewTask()
        #expect(tracker.newTaskGroup == nil)
        #expect(tracker.newTask?.prompt == "New Task for today")
        tracker.newTask?.title = "Buy milk"
        await tracker.createTask()
        #expect(tracker.outline == [
            "Overdue: Renew passport", "Due today: Pay rent, Call the bank", "Planned for today: Buy milk"
        ])
    }

    @Test func aNewTaskWithoutATitleKeepsTheFieldAndSaysWhy() async {
        tracker.startNewTask()
        tracker.newTask?.title = "  "
        await tracker.createTask()
        #expect(tracker.newTask?.errorMessage != nil)
        tracker.newTask?.title = "Buy milk"
        #expect(tracker.newTask?.errorMessage == nil)
        tracker.open(.allTasks)
        #expect(tracker.newTask == nil)
    }

    private func create(_ title: String, in name: String) async throws {
        tracker.startNewTask(in: try group(name))
        tracker.newTask?.title = title
        await tracker.createTask()
    }

    private func group(_ name: String) throws -> TaskGroup {
        try #require(tracker.groups.first { $0.name == name })
    }

    private func outline(of view: TrackerViewID) async -> [String] {
        tracker.open(view)
        await tracker.refresh()
        return tracker.outline
    }
}

private extension TrackerModel {
    /// The name of each shown group with the titles of its Tasks.
    var outline: [String] {
        groups.map { "\($0.name): " + $0.tasks.map(\.title).joined(separator: ", ") }
    }
}
