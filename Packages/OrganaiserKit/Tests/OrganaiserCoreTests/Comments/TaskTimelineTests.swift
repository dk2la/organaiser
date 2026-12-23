import Foundation
import OrganaiserCore
import Testing

/// Comments and changes of a Task as one story, oldest first.
struct TaskTimelineTests {
    private let claude = Actor.agent(name: "Claude")
    private let clock = FixedWallClock(now: day(0, hour: 10))
    private let commands: CommandLayer

    init() {
        commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
    }

    /// Runs a command a minute after the one before.
    @discardableResult
    private func run<C: Command>(_ command: C, as actor: Actor = .user) async throws -> C.Output {
        clock.advance(by: 60)
        return try await commands.execute(command, as: actor)
    }

    private func timeline(_ task: String = "T-1") async throws -> [TimelineItem] {
        try await commands.execute(ListTaskTimeline(task: task, limit: 1_000), as: .user).items
    }

    /// What the timeline says after the creation of the Task.
    private func story(_ task: String = "T-1") async throws -> [String] {
        try await timeline(task).dropFirst().map(\.text)
    }

    private func update(
        _ fields: TaskFields = TaskFields(), of task: String = "T-1", title: String? = nil,
        clear: [ClearableTaskField]? = nil
    ) -> UpdateTasks {
        UpdateTasks([TaskUpdate(task: task, title: title, fields: fields, clear: clear)])
    }

    private func undo() async throws {
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        try await run(UndoChange(entryID: entry.id))
    }

    @Test func commentsAndChangesAreMergedInTheOrderTheyHappened() async throws {
        try await run(CreateTask(title: "Buy milk"))
        let comment = try await run(CreateComment(task: "T-1", text: "**Oat** milk"), as: claude)
        try await run(MoveTask(task: "T-1", category: .started), as: .automatic(rule: .gitHub))
        try await run(CreateComment(task: "T-1", text: "Thanks"))

        let items = try await timeline()

        #expect(items.map(\.text)
            == ["Created the Task", "**Oat** milk", "Moved from “Backlog” to “In Progress”", "Thanks"])
        #expect(items.map(\.kind) == [.change, .comment, .change, .comment])
        #expect(items.map(\.actor) == [.user, claude, .automatic(rule: .gitHub), .user])
        #expect(items[1].id == comment.id)
        #expect(items[1].time == comment.createdAt)
        let log = try await commands.execute(ListActivityLog(), as: .user)
        #expect(log.map(\.id).contains(items[2].id))
    }

    @Test func everyFieldIsToldWithItsValues() async throws {
        try await run(CreateTask(title: "Buy milk"))
        try await run(update(title: "Buy oat milk"))
        try await run(update(TaskFields(priority: .low)))
        try await run(update(TaskFields(priority: .high)))
        try await run(update(TaskFields(description: "2 packs", deadline: .december(24), agent: "Claude")))
        try await run(update(TaskFields(description: "3 packs", plannedDate: Day(year: 2027, month: 1, day: 8))))
        try await run(update(clear: [.description, .deadline, .plannedDate, .priority, .agent]))

        #expect(try await story() == [
            "Renamed from “Buy milk” to “Buy oat milk”",
            "Set the priority to Low",
            "Changed the priority from Low to High",
            "Added a description, set the Deadline to Thu, Dec 24, set the Agent to Claude",
            "Changed the description, set the Planned date to Fri, Jan 8, 2027",
            """
            Removed the description, removed the priority (High), removed the Deadline (Thu, Dec 24), \
            removed the Planned date (Fri, Jan 8, 2027), removed the Agent (Claude)
            """
        ])
    }

    @Test func statusesHaveTheNamesTheyHadThen() async throws {
        let review = try await run(CreateStatus(name: "Review", category: .started))
        try await run(CreateTask(title: "Plan"))
        try await run(MoveTask(task: "T-1", statusID: review.id))
        try await run(RenameStatus(statusID: review.id, name: "Check"))
        try await run(MoveTask(task: "T-1", category: .unstarted))
        try await run(MoveTask(task: "T-1", statusID: review.id))
        try await run(DeleteStatus(statusID: review.id), as: claude)

        let story = try await story()

        #expect(story.prefix(3) == [
            "Moved from “Backlog” to “Review”", "Moved from “Check” to “To Do”", "Moved from “To Do” to “Check”"
        ])
        #expect(story.count == 4)
        #expect(story.last?.hasPrefix("Moved from “Check” to “") == true)
    }

    @Test func aBulkChangeTellsOnlyWhatHappenedToThisTask() async throws {
        try await run(CreateTasks([NewTask(title: "One"), NewTask(title: "Two")]))
        try await run(UpdateTasks([
            TaskUpdate(task: "T-1", fields: TaskFields(category: .started, priority: .high)),
            TaskUpdate(task: "T-2", title: "Zwei")
        ]), as: claude)

        #expect(try await timeline("T-1").map(\.text)
            == ["Created the Task", "Moved from “Backlog” to “In Progress”, set the priority to High"])
        #expect(try await timeline("T-2").map(\.text) == ["Created the Task", "Renamed from “Two” to “Zwei”"])
    }

    @Test func movingBetweenProjectsAndANewProjectKeyAreTold() async throws {
        try await run(CreateProject(name: "Work", key: "WORK"))
        try await run(CreateTask(title: "Plan"))
        try await run(MoveTaskToProject(task: "T-1", projectKey: "WORK"))
        try await run(ChangeProjectKey(projectKey: "WORK", newKey: "JOB"))
        try await run(update(of: "JOB-1", clear: [.projectKey]))

        #expect(try await story("T-1") == [
            "Moved to Project “Work” as WORK-1", "Changed the Task key from WORK-1 to JOB-1",
            "Moved out of Project “Work” as T-2"
        ])
    }

    @Test func aStatusThatChangesCategoryCompletesItsTasks() async throws {
        let review = try await run(CreateStatus(name: "Review", category: .started))
        try await run(CreateTask(title: "Plan"))
        try await run(MoveTask(task: "T-1", statusID: review.id))
        try await run(SetStatusCategory(statusID: review.id, category: .completed))
        try await run(SetStatusCategory(statusID: review.id, category: .started))

        #expect(try await story().suffix(2) == [
            "Completed, because “Review” changed its category", "Reopened, because “Review” changed its category"
        ])
    }

    @Test func checklistTrashAndUndoAreTold() async throws {
        try await run(CreateTask(title: "Plan"))
        try await run(AddChecklistItem(task: "T-1", title: "Draft"))
        let task = try await run(DeleteTask(task: "T-1"))
        try await run(RestoreFromTrash(item: task.id))
        try await run(update(TaskFields(priority: .high)))
        try await undo()

        #expect(try await story() == [
            "Added Checklist item “Draft”", "Moved to Trash", "Restored from Trash", "Set the priority to High",
            "Undo: removed the priority (High)"
        ])
    }

    @Test func aNewPlaceInTheManualOrderIsNoPartOfTheStory() async throws {
        try await run(CreateTask(title: "One"))
        try await run(CreateTask(title: "Two"))
        try await run(ReorderTasks(["T-1"], to: .bottom))

        #expect(try await story().isEmpty)
    }

    @Test func aCommentStandsForItselfAndOnlyItsDeletionOrSomeoneElsesEditIsAChange() async throws {
        try await run(CreateTask(title: "Plan"))
        let comment = try await run(CreateComment(task: "T-1", text: "Two packs"))
        try await run(EditComment(comment: comment.id, text: "Three packs"))
        let edited = clock.now
        #expect(try await story() == ["Three packs"])
        #expect(try await timeline().last?.editedAt == edited)

        try await run(EditComment(comment: comment.id, text: "Four packs"), as: claude)
        #expect(try await story() == ["Four packs", "Edited the Comment “Four packs”"])
        #expect(try await timeline().map(\.actor) == [.user, .user, claude])

        try await run(DeleteComment(comment: comment.id))
        #expect(try await story() == ["Edited the Comment “Four packs”", "Deleted the Comment “Four packs”"])

        try await undo()
        #expect(try await story().last == "Undo: brought back the Comment “Four packs”")
    }

    @Test func whatTheAppSetUpByItselfIsNoChange() async throws {
        let task = Task(
            id: UUID(), key: TaskKey(prefix: "WORK", number: 1), title: "Old", statusID: Status.defaults[1].id,
            createdAt: day(-9), projectID: UUID())
        let project = Project(id: task.projectID ?? UUID(), name: "Work", key: "WORK", createdAt: day(-9))
        let commands = CommandLayer(
            store: InMemoryTrackerStore(records: [.project(project), .task(task)]), clock: clock)

        #expect(try await commands.execute(ListTaskTimeline(task: "WORK-1"), as: .user).items.isEmpty)
    }

    @Test func aLongTimelineIsReadInPagesFromItsEnd() async throws {
        try await run(CreateTask(title: "Plan"))
        for number in 1...6 { try await run(CreateComment(task: "T-1", text: "\(number)")) }

        let latest = try await run(ListTaskTimeline(task: "T-1", limit: 3))
        #expect(latest.items.map(\.text) == ["4", "5", "6"])
        #expect(latest.omitted == 4)

        let earlier = try await run(ListTaskTimeline(task: "T-1", limit: 5, before: latest.items.first?.id))
        #expect(earlier.items.map(\.text) == ["Created the Task", "1", "2", "3"])
        #expect(earlier.omitted == 0)

        await #expect(throws: CommandError.validation(field: "limit", message: "The limit must be at least 1.")) {
            try await run(ListTaskTimeline(task: "T-1", limit: 0))
        }
        await #expect(throws: CommandError.notFound("The timeline item to start before")) {
            try await run(ListTaskTimeline(task: "T-1", before: UUID()))
        }
    }
}

/// Reading a Task gives the Agent what it needs to work on it, and not everything that ever happened.
struct TaskDetailsTimelineTests {
    private let clock = FixedWallClock(now: day(0, hour: 10))

    @Test func theTaskComesWithItsLatestCommentsAndChanges() async throws {
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        _ = try await commands.execute(CreateTask(title: "Plan"), as: .user)
        for number in 1...25 {
            clock.advance(by: 60)
            _ = try await commands.execute(CreateComment(task: "T-1", text: "Comment \(number)"), as: .user)
        }
        for number in 1...60 {
            clock.advance(by: 60)
            _ = try await commands.execute(EditTask(task: "T-1", title: "Plan \(number)"), as: .agent(name: "Claude"))
        }

        let timeline = try await commands.execute(GetTask(task: "T-1"), as: .user).timeline

        // The many changes do not push the Comments out.
        #expect(timeline.items.filter { $0.kind == .comment }.map(\.text) == (6...25).map { "Comment \($0)" })
        #expect(timeline.items.filter { $0.kind == .change }.count == 30)
        #expect(timeline.items.last?.text == "Renamed from “Plan 59” to “Plan 60”")
        #expect(timeline.items.map(\.time) == timeline.items.map(\.time).sorted())
        #expect(timeline.omitted == 86 - 50)
    }

    @Test func aVeryLongCommentIsShortenedAndSaysSo() async throws {
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        _ = try await commands.execute(CreateTask(title: "Plan"), as: .user)
        clock.advance(by: 60)
        let text = String(repeating: "word ", count: 2_000) + "end"
        _ = try await commands.execute(CreateComment(task: "T-1", text: text), as: .user)
        clock.advance(by: 60)
        _ = try await commands.execute(CreateComment(task: "T-1", text: "Short"), as: .user)

        let items = try await commands.execute(GetTask(task: "T-1"), as: .user).timeline.items

        #expect(items.map(\.isShortened) == [nil, true, nil])
        #expect(items[1].text.count < 2_100)
        #expect(try await commands.execute(ListTaskTimeline(task: "T-1"), as: .user).items[1].text == text)
    }

    /// 20,000 entries, some with many changes. In a debug build it takes well under half a second.
    @Test func aLongActivityLogDoesNotMakeItSlow() async throws {
        let start = day(-400)
        let tasks = (0..<2_000).map { number in
            Task(
                id: UUID(), key: TaskKey(prefix: "T", number: number + 1), title: "Task \(number)",
                statusID: Status.defaults[0].id, createdAt: start)
        }
        let entries = (0..<20_000).map { number in
            let changed = (0..<(number % 100 == 0 ? 50 : 1)).map { tasks[(number + $0) % tasks.count] }
            return ActivityEntry(
                id: UUID(), time: start.addingTimeInterval(Double(number)), actor: .user, commandName: "update_tasks",
                arguments: "{}", changes: changed.map { task in
                    var before = task
                    before.title = "Before"
                    return RecordChange(before: .task(before), after: .task(task))
                })
        }
        let commands = CommandLayer(
            store: InMemoryTrackerStore(
                records: tasks.map(TrackerRecord.task) + entries.map(TrackerRecord.activityEntry)),
            clock: clock)
        _ = try await commands.execute(ListProjects(), as: .user)  // Loads the data.

        var fastest = Duration.seconds(1_000)
        for _ in 0..<5 where fastest >= .seconds(1) {
            let watch = ContinuousClock()
            let began = watch.now
            let timeline = try await commands.execute(ListTaskTimeline(task: "T-1"), as: .user)
            fastest = min(fastest, began.duration(to: watch.now))
            #expect(timeline.items.count >= 10)
        }

        #expect(fastest < .seconds(1))
    }
}
