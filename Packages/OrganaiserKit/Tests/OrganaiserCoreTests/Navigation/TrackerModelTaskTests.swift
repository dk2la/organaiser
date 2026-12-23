import Foundation
import OrganaiserCore
import Testing

/// Creating and changing Tasks from the open view.
@MainActor
struct TrackerModelTaskTests {
    private let bed = ViewTestbed()
    private let tracker: TrackerModel

    init() {
        tracker = TrackerModel(commands: bed.commands)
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
        try await create("New bug", in: "Bug")
        #expect(try group("Bug").tasks.map(\.title).sorted() == ["Crash", "New bug", "Old bug"])
    }

    @Test func aParentGroupMakesDroppedAndNewTasksItsSubtasks() async throws {
        let task = try #require(UUID(uuidString: try await bed.task("Pack")))
        let trip = try await bed.commands.execute(CreateTask(title: "Trip"), as: .user)
        _ = try await bed.commands.execute(
            CreateTasks([NewTask(title: "Book", fields: TaskFields(parent: trip.key.description))]), as: .user)
        tracker.open(.allTasks)
        tracker.options.select(grouping: try #require(tracker.options.groupings.first { $0.name == "Parent" }))
        await tracker.refresh()
        let name = try #require(tracker.result?.groups.first { $0.tasks.contains { $0.title == "Book" } }?.name)

        await tracker.drop([task], on: try group(name))
        #expect(try group(name).tasks.map(\.title).sorted() == ["Book", "Pack"])
        try await create("Insure", in: name)
        #expect(try group(name).tasks.map(\.title).sorted() == ["Book", "Insure", "Pack"])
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

    @Test func droppingWhereAColumnAndASwimlaneMeetSetsBoth() async throws {
        let work = try await bed.project("Work", "WORK")
        let dragged = try #require(UUID(uuidString: try await bed.task("Low", in: "WORK", priority: .low)))
        try await bed.task("Urgent", in: "WORK", priority: .urgent)
        tracker.open(.project(work.id))
        tracker.switchLayout()
        try divide(by: "Priority")
        await tracker.refresh()
        #expect(tracker.lanes?.map(\.name) == ["Urgent", "Low"])
        #expect(tracker.lanes?.map(\.count) == [1, 1])

        let lane = try #require(tracker.lanes?.first)
        // Nothing is there yet, and it still takes Tasks.
        let cell = try group("In Progress").part(in: lane)
        #expect(cell.tasks.isEmpty)
        #expect(tracker.acceptsDrop(on: cell))
        #expect(tracker.canCreateTask(in: cell))
        #expect(tracker.newTaskFields(in: cell).priority == .urgent)
        await tracker.drop([dragged], on: cell)

        #expect(try group("In Progress").part(in: lane).tasks.map(\.title) == ["Low"])
        #expect(tracker.lanes?.map(\.name) == ["Urgent"])
        #expect(try !tracker.canCreateTask(in: group("Done").part(in: lane)))
    }

    @Test func swimlanesAndPartsOfAListByStatusStartWithWhatIsUnderWay() async throws {
        _ = try await bed.project("Work", "WORK")
        try await bed.task("Later", in: "WORK", priority: .low)
        try await bed.task("Now", in: "WORK", priority: .low, category: .started)
        tracker.open(.allTasks)
        tracker.options.select(grouping: try #require(tracker.options.groupings.first { $0.name == "Priority" }))
        try divide(by: "Status category")
        for _ in 0..<2 {
            await tracker.refresh()
            #expect(tracker.lanes?.map(\.name) == ["Started", "Backlog"])
            tracker.switchLayout()
        }
        #expect(tracker.groups.first { $0.name == "Low" }?.parts.map { $0.subgroup?.name } == ["Started", "Backlog"])
    }

    private func divide(by name: String) throws {
        tracker.options.select(subgrouping: try #require(tracker.options.subgroupings.first { $0.name == name }))
    }

    // MARK: Creating a Task

    @Test func aNewTaskTakesWhatTheUserFiltersBy() async throws {
        _ = try await bed.project("Work", "WORK")
        tracker.open(.allTasks)
        await tracker.refresh()
        await tracker.options.load()
        for (property, value) in [(TaskProperty.priority, "high"), (.project, "Work")] {
            let options = try #require(tracker.options.properties?[property]?.options)
            let id = try #require(tracker.options.addCondition(on: property))
            tracker.options.toggle(try #require(options.first { $0.id == value || $0.name == value }).id, for: id)
        }

        let fields = tracker.newTaskFields()
        #expect(fields.priority == .high)
        #expect(fields.projectKey == "WORK")
    }

    @Test func aNewTaskGoesIntoTheOpenProjectsBacklog() async throws {
        let work = try await bed.project("Work", "WORK")
        tracker.open(.project(work.id))
        tracker.switchLayout()
        await tracker.refresh()
        try await create("Write report")
        #expect(try group("Backlog").tasks.map(\.key.description) == ["WORK-1"])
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
        try await create("Buy milk")
        #expect(tracker.outline == [
            "Overdue: Renew passport", "Due today: Pay rent, Call the bank", "Planned for today: Buy milk"
        ])
    }

    @Test func aNewTaskInAnEpicOrMilestoneOfAViewAcrossProjectsGetsItsProject() async throws {
        _ = try await bed.project("Home", "HOME")
        _ = try await bed.project("Work", "WORK")
        try await bed.commands.epic("Launch", in: "WORK", milestones: ["Beta"])
        _ = try await bed.commands.execute(CreateTasks([NewTask(title: "First", fields: TaskFields(
            projectKey: "WORK", epic: "Launch", milestone: "Beta"))]), as: .user)
        tracker.open(.allTasks)
        for (grouping, name) in [("Epic", "Launch"), ("Milestone", "Beta")] {
            tracker.options.select(grouping: try #require(tracker.options.groupings.first { $0.name == grouping }))
            await tracker.refresh()
            let group = try #require(tracker.groups.first { $0.name.contains(name) })
            #expect(tracker.newTaskFields(in: group).projectKey == "WORK")
            try await create(grouping, in: group.name)
        }
        #expect(try await bed.commands.place(of: "WORK-2") == "Launch / -")
        #expect(try await bed.commands.place(of: "WORK-3") == "Launch / Beta")
    }

    /// Creates a Task with what the dialog for it is filled in with.
    private func create(_ title: String, in name: String? = nil) async throws {
        let fields = tracker.newTaskFields(in: try name.map { try group($0) })
        _ = try await bed.commands.execute(CreateTasks([NewTask(title: title, fields: fields)]), as: .user)
        await tracker.refresh()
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
