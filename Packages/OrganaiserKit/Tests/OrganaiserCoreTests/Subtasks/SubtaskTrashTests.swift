import Foundation
import OrganaiserCore
import Testing

/// Deleting and restoring a parent with its subtasks.
struct SubtaskTrashTests {
    /// ORG-1 has ORG-2, which has ORG-3, and WORK-1.
    private func tree() async throws -> SubtaskBed {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One", in: "ORG", .tree("Two", .tree("Three")), .tree("Elsewhere", in: "WORK")))
        return bed
    }

    @discardableResult
    private func delete(_ key: String, in bed: SubtaskBed) async throws -> UUID {
        try await bed.run(DeleteTask(task: key)).id
    }

    @Test func aParentTakesItsSubtasksAlongAtEveryDepth() async throws {
        let bed = try await tree()

        let one = try await delete("ORG-1", in: bed)

        #expect(try await bed.openKeys().isEmpty)
        #expect(try await bed.trash() == ["ORG-1 +3"])
        try await bed.run(RestoreFromTrash(item: one))
        #expect(try await bed.openKeys() == ["ORG-1", "ORG-2", "ORG-3", "WORK-1"])
        #expect(try await bed.subtasks("ORG-1") == ["ORG-2", "WORK-1"])
        #expect(try await bed.subtasks("ORG-2") == ["ORG-3"])
        #expect(try await bed.trash().isEmpty)
    }

    @Test func aSubtaskThatWasInTrashOnItsOwnStaysThere() async throws {
        let bed = try await tree()
        let two = try await delete("ORG-2", in: bed)

        let one = try await delete("ORG-1", in: bed)
        #expect(try await bed.trash() == ["ORG-1 +1", "ORG-2 +1"])
        try await bed.run(RestoreFromTrash(item: one))

        #expect(try await bed.openKeys() == ["ORG-1", "WORK-1"])
        #expect(try await bed.trash() == ["ORG-2 +1"])
        try await bed.run(RestoreFromTrash(item: two))
        #expect(try await bed.parent("ORG-3") == "ORG-2")
        #expect(try await bed.parent("ORG-2") == "ORG-1")
    }

    /// It has no parent until that one is back.
    @Test func aSubtaskComesBackOnItsOwnWithItsSubtasks() async throws {
        let bed = try await tree()
        let two = try await bed.details("ORG-2").task.id
        let one = try await delete("ORG-1", in: bed)

        try await bed.run(RestoreFromTrash(item: two))

        #expect(try await bed.openKeys() == ["ORG-2", "ORG-3"])
        #expect(try await bed.parent("ORG-2") == nil)
        #expect(try await bed.details("ORG-2").task.parentID == nil)
        #expect(try await bed.parent("ORG-3") == "ORG-2")
        #expect(try await bed.trash() == ["ORG-1 +1"])
        try await bed.run(RestoreFromTrash(item: one))
        #expect(try await bed.parent("ORG-2") == "ORG-1")
    }

    @Test func deletingAndRestoringAreUndoneAsOne() async throws {
        let bed = try await tree()
        let two = try await delete("ORG-2", in: bed)
        let one = try await delete("ORG-1", in: bed)

        try await bed.undo()
        #expect(try await bed.openKeys() == ["ORG-1", "WORK-1"])
        #expect(try await bed.trash() == ["ORG-2 +1"])

        try await bed.run(DeleteTask(task: "ORG-1"))
        try await bed.run(RestoreFromTrash(item: one))
        try await bed.undo()
        #expect(try await bed.trash() == ["ORG-1 +1", "ORG-2 +1"])
        try await bed.run(RestoreFromTrash(item: two))
        #expect(try await bed.openKeys() == ["ORG-2", "ORG-3"])
    }

    @Test func deletingAParentPermanentlyTakesWhatWentToTrashWithIt() async throws {
        let bed = try await tree()
        try await delete("ORG-2", in: bed)
        let one = try await delete("ORG-1", in: bed)

        try await bed.run(DeleteFromTrash(item: one))

        #expect(try await bed.trash() == ["ORG-2 +1"])
        let two = try #require(try await bed.commands.execute(ListTrash(), as: .user).first).id
        try await bed.run(RestoreFromTrash(item: two))
        #expect(try await bed.parent("ORG-2") == nil)
        #expect(try await bed.subtasks("ORG-2") == ["ORG-3"])
        // Its parent is gone, so it can get another one.
        try await bed.create(.tree("New"))
        try await bed.update(TaskUpdate(task: "ORG-2", fields: TaskFields(parent: "T-1")))
        #expect(try await bed.parent("ORG-2") == "T-1")
    }

    @Test func deletingPermanentlyIsUndone() async throws {
        let bed = try await tree()
        let one = try await delete("ORG-1", in: bed)
        try await bed.run(DeleteFromTrash(item: one))
        #expect(try await bed.trash().isEmpty)

        try await bed.undo()

        #expect(try await bed.trash() == ["ORG-1 +3"])
        try await bed.run(EmptyTrash())
        #expect(try await bed.trash().isEmpty)
    }

    /// The Tasks of another Project are not deleted with a Project.
    @Test func aProjectTakesOnlyItsOwnTasks() async throws {
        let bed = try await tree()
        let project = try await bed.run(DeleteProject(projectKey: "ORG"))

        #expect(try await bed.openKeys() == ["WORK-1"])
        #expect(try await bed.parent("WORK-1") == nil)
        #expect(try await bed.trash() == ["ORG +3"])
        try await bed.run(RestoreFromTrash(item: project.id))
        #expect(try await bed.subtasks("ORG-1") == ["ORG-2", "WORK-1"])
    }

    /// The subtask is in a Project that went to Trash meanwhile, so it comes back with that.
    @Test func aSubtaskWhoseProjectIsInTrashWaitsForItsProject() async throws {
        let bed = try await tree()
        let one = try await delete("ORG-1", in: bed)
        let work = try await bed.run(DeleteProject(projectKey: "WORK"))
        #expect(try await bed.trash() == ["ORG-1 +3", "WORK"])

        try await bed.run(RestoreFromTrash(item: one))

        #expect(try await bed.subtasks("ORG-1") == ["ORG-2"])
        #expect(try await bed.trash() == ["WORK +1"])
        try await bed.run(RestoreFromTrash(item: work.id))
        #expect(try await bed.subtasks("ORG-1") == ["ORG-2", "WORK-1"])
    }

    @Test func emptyingTrashLeavesNothing() async throws {
        let bed = try await tree()
        try await delete("ORG-1", in: bed)
        try await bed.run(DeleteProject(projectKey: "ORG"))

        try await bed.run(EmptyTrash())

        #expect(try await bed.trash().isEmpty)
    }

    /// Two devices can each delete one of two Tasks that took the other along. Neither may vanish from Trash.
    @Test func tasksThatWentToTrashWithEachOtherAreBothListed() async throws {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One"), .tree("Two"))
        var tasks = try await bed.commands.execute(ListTasks(), as: .user).groups.flatMap(\.tasks)
        for index in tasks.indices {
            tasks[index].deletedAt = bed.clock.now
            tasks[index].deletedWithTask = tasks[1 - index].id
        }
        let device = Device(records: tasks.map(TrackerRecord.task))

        let trash = try await device.commands.execute(ListTrash(), as: .user)

        #expect(trash.count == 2)
        for entry in trash { _ = try await device.commands.execute(RestoreFromTrash(item: entry.id), as: .user) }
        #expect(try await device.taskTitles() == ["One", "Two"])
    }

    @Test func undoingTheCreationOfAParentIsRefusedWhileItHasSubtasks() async throws {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One"))
        let creation = try await bed.commands.lastEntry().id
        try await bed.run(CreateTask(title: "Two", parent: "T-1"))

        let message = await bed.message { try await bed.run(UndoChange(entryID: creation)) }

        #expect(message == "This change can no longer be undone: the Task has subtasks, such as T-2.")
        try await bed.undo()
        try await bed.run(UndoChange(entryID: creation))
        #expect(try await bed.openKeys().isEmpty)
    }

    @Test func undoNeitherBringsBackAParentThatIsGoneNorALoop() async throws {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One", .tree("Two")), .tree("Three"))
        try await bed.update(TaskUpdate(task: "T-2", clear: [.parent]))
        let detaching = try await bed.commands.lastEntry().id

        try await bed.update(TaskUpdate(task: "T-1", fields: TaskFields(parent: "T-2")))
        #expect(await bed.message { try await bed.run(UndoChange(entryID: detaching)) }
            == "This change can no longer be undone: T-1 would be a subtask of itself.")

        try await bed.update(TaskUpdate(task: "T-1", clear: [.parent]))
        try await bed.run(DeleteFromTrash(item: try await delete("T-1", in: bed)))
        #expect(await bed.message { try await bed.run(UndoChange(entryID: detaching)) }
            == "This change can no longer be undone: the parent of T-2 was deleted permanently.")
    }
}
