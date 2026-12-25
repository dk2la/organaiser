import Foundation
import OrganaiserCore
import Testing

/// How the Activity log and the timelines tell changes to subtasks.
struct SubtaskTimelineTests {
    private func timeline(_ bed: SubtaskBed, _ task: String) async throws -> [String] {
        try await bed.details(task).timeline.items.map(\.text)
    }

    private func summary(_ bed: SubtaskBed) async throws -> String { try await bed.commands.lastEntry().summary }

    @Test func bothTasksTellThatOneIsASubtaskOfTheOther() async throws {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One"), .tree("Two"), .tree("Three"))
        try await bed.run(CreateTask(title: "Four", parent: "T-1"))
        #expect(try await timeline(bed, "T-4") == ["Created the Task"])

        try await bed.update(TaskUpdate(task: "T-2", fields: TaskFields(parent: "T-1")))
        #expect(try await summary(bed) == "Made Task T-2 “Two” a subtask of T-1")
        try await bed.update(TaskUpdate(task: "T-2", fields: TaskFields(parent: "T-3")))
        #expect(try await summary(bed) == "Made Task T-2 “Two” a subtask of T-3")
        try await bed.update(TaskUpdate(task: "T-2", clear: [.parent]))
        #expect(try await summary(bed) == "Detached Task T-2 “Two” from T-3")

        #expect(try await timeline(bed, "T-1") == [
            "Created the Task", "Added the subtask T-4", "Added the subtask T-2", "Removed the subtask T-2"
        ])
        #expect(try await timeline(bed, "T-2") == [
            "Created the Task", "Made a subtask of T-1", "Moved from parent T-1 to T-3", "Detached from parent T-3"
        ])
        #expect(try await timeline(bed, "T-3")
            == ["Created the Task", "Added the subtask T-2", "Removed the subtask T-2"])
    }

    @Test func aParentCreatedWithItsSubtasksIsOneItem() async throws {
        let bed = try await SubtaskBed()

        try await bed.create(.tree("One", .tree("Two"), .tree("Three", .tree("Four"))))

        #expect(try await timeline(bed, "T-1") == ["Created the Task, added the subtasks T-2, T-3"])
    }

    @Test func whatGoesAlongWithAParentIsCountedAndNotListed() async throws {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One", in: "ORG", .tree("Two", .tree("Three"))))

        let one = try await bed.run(DeleteTask(task: "ORG-1"))
        #expect(try await summary(bed) == "Moved Task ORG-1 “One” to Trash with 2 subtasks")
        try await bed.run(RestoreFromTrash(item: one.id))
        #expect(try await summary(bed) == "Restored Task ORG-1 “One” from Trash with 2 subtasks")
        #expect(try await timeline(bed, "ORG-3").suffix(2)
            == ["Moved to Trash with its parent", "Restored from Trash"])
        try await bed.run(MoveTaskToProject(task: "ORG-2", projectKey: "WORK"))
        #expect(try await summary(bed) == "Moved Task ORG-2 “Two” to Project WORK as WORK-1 with 1 subtask")
        try await bed.run(DeleteTask(task: "WORK-1"))
        try await bed.undo()
        #expect(try await summary(bed) == "Undo: restored Task WORK-1 “Two” from Trash with 1 subtask")
        try await bed.run(DeleteTask(task: "WORK-1"))
        try await bed.run(EmptyTrash())
        #expect(try await summary(bed) == "Deleted Task WORK-1 “Two” permanently with 1 subtask")
    }
}
