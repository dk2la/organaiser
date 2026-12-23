import Foundation
import OrganaiserCore
import Testing

/// A subtask in the dialog starts with what its parent has, and the user can choose to be without it.
@MainActor
struct NewTaskSubtaskTests {
    private let bed = NewTaskTestbed()

    /// WORK-1 with a priority and an epic, and the dialog for a subtask of it.
    private func open() async throws -> NewTaskModel {
        _ = try await bed.project("Work", "WORK")
        try await bed.commands.epic("Launch", in: "WORK")
        _ = try await bed.commands.execute(CreateTasks([NewTask(title: "Trip", fields: TaskFields(
            projectKey: "WORK", priority: .high, epic: "Launch"))]), as: .user)
        let model = await bed.open(.new(TaskFields(parent: "WORK-1")))
        #expect(model.values?.priority == .high)
        #expect(model.values?.epic?.name == "Launch")
        return model
    }

    @Test func noPriorityAndNoEpicStay() async throws {
        let model = try await open()

        try await model.set(.priority, typing: "no priority")
        try await model.set(.epic, typing: "no epic")
        #expect(model.values?.priority == nil)
        #expect(model.values?.epic == nil)
        model.title = "Hotel"
        await model.create()

        let task = try await bed.details("WORK-2")
        #expect(task.parent?.key.description == "WORK-1")
        #expect(task.task.priority == nil)
        #expect(task.epic == nil)
    }

    @Test func aValueCanBeChosenAgain() async throws {
        let model = try await open()
        try await model.set(.priority, typing: "no priority")
        try await model.set(.epic, typing: "no epic")

        try await model.set(.priority, typing: "low")
        try await model.set(.epic, typing: "launch")
        model.title = "Hotel"
        await model.create()

        let task = try await bed.details("WORK-2")
        #expect(task.task.priority == .low)
        #expect(task.epic?.name == "Launch")
    }

    @Test func noProjectStaysForTheNextTaskToo() async throws {
        let model = try await open()
        try await model.set(.project, typing: "no project")
        #expect(model.values?.project == nil)
        #expect(model.errorMessage == nil)
        model.createsMore = true
        for title in ["Hotel", "Flights"] {
            model.title = title
            await model.create()
        }

        for key in ["T-1", "T-2"] { #expect(try await bed.details(key).parent?.key.description == "WORK-1") }
        // The rest starts anew.
        #expect(model.values?.priority == .high)
    }

    @Test func aDraftKeepsIt() async throws {
        let model = try await open()
        try await model.set(.priority, typing: "no priority")
        model.title = "Hotel"
        await model.saveDraft()

        let draft = try #require(try await bed.drafts().first)
        #expect(draft.task.clear == [.priority])
        #expect(draft.dropped.isEmpty)
        let opened = await bed.open(.draft(draft))
        #expect(opened.values?.priority == nil)
        #expect(opened.values?.epic?.name == "Launch")
        await opened.create()

        #expect(try await bed.details("WORK-2").task.priority == nil)
        #expect(try await bed.details("WORK-2").epic?.name == "Launch")
    }

    /// Text left in the dialog comes back with it.
    @Test func textLeftOnThisDeviceKeepsIt() async throws {
        let model = try await open()
        try await model.set(.epic, typing: "no epic")
        model.title = "Hotel"
        model.leave()

        #expect(await bed.open().values?.epic == nil)
    }
}
