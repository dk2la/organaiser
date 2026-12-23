import Foundation
import OrganaiserCore
import Testing

/// How Tasks get into sprints and out of them.
struct TaskSprintTests {
    @Test func aTaskTakesASprintOfItsProjectByNumberNameOrId() async throws {
        let bed = try await SprintBed.weekly()
        let sprints = try await bed.sprints().map(\.sprint)
        try await bed.task("Task")
        for (reference, number) in [
            ("current", 1), ("Next", 2), ("3", 3), ("sprint 2", 2), (sprints[0].id.uuidString, 1)
        ] {
            let task = try await bed.update("ORG-1", TaskFields(sprint: reference))
            #expect(task.sprintID == sprints[number - 1].id)
            #expect(try await bed.sprint(of: "ORG-1") == number)
        }
        try await bed.update("ORG-1", TaskFields(), clear: [.sprint])
        #expect(try await bed.sprint(of: "ORG-1") == nil)
        try await bed.undo()
        #expect(try await bed.sprint(of: "ORG-1") == 1)
    }

    @Test func aSprintThatMakesNoSenseIsRefused() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.run(CreateProject(name: "Other", key: "OTH"))
        try await bed.task("Task")
        try await bed.run(CreateTasks([NewTask(title: "Free"), NewTask(
            title: "Other", fields: TaskFields(projectKey: "OTH"))]))
        bed.clock.now = day(8)
        for (task, sprint, words) in [
            ("ORG-1", "9", "plans up to Sprint 4"), ("ORG-1", "soon", "no sprint “soon”"), ("ORG-1", "previous", "is over"),
            ("OTH-1", "current", "does not use sprints"), ("T-1", "current", "Only Tasks of a Project")
        ] {
            let message = await bed.message { try await bed.update(task, TaskFields(sprint: sprint)) }
            #expect(message?.contains(words) == true, "\(message ?? "")")
        }
        #expect(await bed.message {
            try await bed.update("ORG-1", TaskFields(sprint: "next"), clear: [.sprint])
        } != nil)
    }

    @Test func thereIsNoCurrentSprintInACooldown() async throws {
        let bed = try await SprintBed.weekly(SetUpSprints(
            projectKey: "ORG", isOn: true, weeks: 1, startDay: .monday, cooldownWeeks: 1))
        bed.clock.now = day(8)
        #expect(await bed.message { try await bed.task("Task", sprint: "current") }?
            .contains("no current sprint now. Sprint 2 starts on 2026-12-28") == true)
    }

    @Test func aFinishedTaskCanStillGoIntoTheSprintItWasFinishedIn() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("Done", .completed)
        try await bed.task("Open", sprint: "current")
        bed.clock.now = day(8)
        try await bed.commands.rollOverSprints()
        try await bed.update("ORG-1", TaskFields(sprint: "previous"))
        #expect(try await bed.sprint(of: "ORG-1") == 1)
        #expect(try await bed.numbers(1) == SprintNumbers(scope: 2, started: 0, completed: 1))

        try await bed.task("Done now", .completed)
        #expect(await bed.message { try await bed.update("ORG-3", TaskFields(sprint: "previous")) } != nil)
    }

    @Test func startedAndCompletedTasksJoinTheCurrentSprintWhereTheProjectWantsIt() async throws {
        let bed = try await SprintBed.weekly()
        for title in ["Started", "Completed", "Canceled", "Kept out", "Planned"] { try await bed.task(title) }
        try await bed.move("ORG-1", to: .started)
        #expect(try await bed.sprint(of: "ORG-1") == nil)
        try await bed.move("ORG-1", to: .unstarted)

        try await bed.run(SetUpSprints(projectKey: "ORG", addsStarted: true))
        let started = try await bed.run(MoveTask(task: "ORG-1", category: .started))
        #expect(started.sprintID == (try await bed.sprints()[0].sprint.id))
        try await bed.move("ORG-2", to: .completed)
        #expect(try await bed.sprint(of: "ORG-2") == nil)

        try await bed.run(SetUpSprints(projectKey: "ORG", addsStarted: false, addsCompleted: true))
        try await bed.move("ORG-2", to: .unstarted)
        try await bed.move("ORG-2", to: .completed)
        try await bed.move("ORG-3", to: .canceled)
        try await bed.update("ORG-4", TaskFields(category: .completed), clear: [.sprint])
        try await bed.update("ORG-5", TaskFields(category: .completed, sprint: "next"))
        #expect(try await [2, 3, 4, 5].asyncMap { try await bed.sprint(of: "ORG-\($0)") } == [1, nil, nil, 2])

        // It belongs to the change of the Status, also for ⌘Z.
        try await bed.task("Last")
        try await bed.move("ORG-6", to: .completed)
        #expect(try await bed.sprint(of: "ORG-6") == 1)
        try await bed.undo()
        #expect(try await bed.sprint(of: "ORG-6") == nil)
    }

    @Test func aReopenedTaskGoesToTheCurrentSprint() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("A", sprint: "current", .completed)
        try await bed.task("B", sprint: "current", .completed)
        bed.clock.now = day(8)
        try await bed.commands.rollOverSprints()
        try await bed.move("ORG-1", to: .unstarted)
        try await bed.move("ORG-2", to: .backlog)
        #expect(try await bed.sprint(of: "ORG-1") == 2)
        #expect(try await bed.sprint(of: "ORG-2") == nil)
        #expect(try await bed.numbers(1)?.completed == 2)
    }

    @Test func aNewSubtaskToWorkOnTakesTheSprintOfItsParent() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.run(CreateProject(name: "Other", key: "OTH"))
        try await bed.task("Parent", sprint: "next")
        let active = TaskFields(category: .unstarted, parent: "ORG-1")
        let fields = [
            active, TaskFields(category: .started, parent: "ORG-1"), TaskFields(parent: "ORG-1"),
            TaskFields(category: .unstarted, sprint: "current", parent: "ORG-1"),
            TaskFields(projectKey: "OTH", category: .unstarted, parent: "ORG-1")
        ]
        try await bed.run(CreateTasks(fields.map { NewTask(title: "Subtask", fields: $0) }))
        #expect(try await ["ORG-2", "ORG-3", "ORG-4", "ORG-5", "OTH-1"].asyncMap { try await bed.sprint(of: $0) }
            == [2, 2, nil, 1, nil])

        // A parent that was finished in a sprint that is over passes nothing on.
        try await bed.update("ORG-1", TaskFields(category: .completed, sprint: "current"))
        bed.clock.now = day(8)
        try await bed.run(CreateTasks([NewTask(title: "Subtask", fields: active)]))
        #expect(try await bed.sprint(of: "ORG-6") == nil)
    }

    @Test func aTaskThatMovesToAnotherProjectLeavesItsSprint() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.run(CreateProject(name: "Other", key: "OTH"))
        try await bed.run(SetUpSprints(projectKey: "OTH", isOn: true, weeks: 1, startDay: .monday))
        try await bed.task("Task", sprint: "current")
        try await bed.run(MoveTaskToProject(task: "ORG-1", projectKey: "OTH"))
        #expect(try await bed.sprint(of: "OTH-1") == nil)
        try await bed.undo()
        #expect(try await bed.sprint(of: "ORG-1") == 1)

        try await bed.update("ORG-1", TaskFields(projectKey: "OTH", sprint: "next"))
        #expect(try await bed.sprint(of: "OTH-1") == 2)
    }

    @Test func aDraftKeepsItsSprint() async throws {
        let bed = try await SprintBed.weekly()
        for sprint in ["Sprint 1", "next"] {
            try await bed.run(SaveDraft(NewTask(
                title: sprint, fields: TaskFields(projectKey: "ORG", category: .unstarted, sprint: sprint))))
        }
        bed.clock.now = day(1)
        let first = try await bed.sprints()[0].sprint.id.uuidString
        let drafts = try await bed.commands.execute(ListDrafts(), as: .user)
        #expect(Set(drafts.map { $0.task.fields.sprint }) == [first, "next"])

        // A sprint that is over takes no new Task; "next" is another one by now.
        bed.clock.now = day(8)
        let later = try await bed.commands.execute(ListDrafts(), as: .user)
        #expect(Set(later.map { $0.task.fields.sprint }) == [nil, "next"])
        #expect(Set(later.map(\.dropped)) == [["sprint"], []])
    }
}
