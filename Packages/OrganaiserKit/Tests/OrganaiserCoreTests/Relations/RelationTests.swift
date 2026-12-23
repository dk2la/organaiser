import Foundation
import OrganaiserCore
import Testing

/// Tasks that block or relate to each other.
struct RelationTests {
    @Test func bothTasksShowTheRelationFromTheirSide() async throws {
        let bed = try await RelationBed()

        let result = try await bed.add("t-1", .blockedBy, "T-2", "T-3")
        try await bed.add("T-2", .related, "T-3")

        #expect(result.map(\.key.description) == ["T-2", "T-3"])
        #expect(result.map(\.title) == ["Two", "Three"])
        #expect(result.map(\.status.name) == ["Backlog", "Backlog"])
        #expect(try await bed.relations("T-1") == ["blockedBy T-2", "blockedBy T-3"])
        #expect(try await bed.relations("T-2") == ["blocks T-1", "related T-3"])
        #expect(try await bed.relations("T-3") == ["blocks T-1", "related T-2"])
    }

    @Test(arguments: [(TaskRelation.Kind.blocks, TaskRelation.Kind.blockedBy), (.related, .related)])
    func aRelationThatExistsIsNotAddedAgain(kind: TaskRelation.Kind, reverse: TaskRelation.Kind) async throws {
        let bed = try await RelationBed()
        try await bed.add("T-1", kind, "T-2")
        let entries = try await bed.commands.execute(ListActivityLog(), as: .user).count

        try await bed.add("T-1", kind, "T-2")
        try await bed.add("T-2", reverse, "T-1")

        #expect(try await bed.relations("T-1") == ["\(kind.rawValue) T-2"])
        #expect(try await bed.commands.execute(ListActivityLog(), as: .user).count == entries)
    }

    @Test func aRelationIsRemovedFromEitherSide() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-1", .blocks, "T-2", "T-3")

        #expect(try await bed.remove("T-2", .blockedBy, "T-1").isEmpty)
        #expect(try await bed.relations("T-1") == ["blocks T-3"])
        #expect(try await bed.summary() == "Removed the Relation “T-1 blocks T-2”")

        try await bed.undo()
        #expect(try await bed.relations("T-1") == ["blocks T-2", "blocks T-3"])
    }

    @Test func severalRelationsAreOneChange() async throws {
        let bed = try await RelationBed()

        try await bed.add("T-1", .blocks, "T-2", "T-3")
        let summary = try await bed.summary()
        #expect(summary.contains("Added the Relation “T-1 blocks T-2”"))
        #expect(summary.contains("Added the Relation “T-1 blocks T-3”"))

        try await bed.undo()
        #expect(try await bed.relations("T-1").isEmpty)
    }

    @Test func theUsersLastRelationIsUndoneLikeAnyChange() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-1", .related, "T-2")

        _ = try await bed.commands.execute(UndoLastChange(), as: .user)

        #expect(try await bed.relations("T-1").isEmpty)
        #expect(try await bed.relations("T-2").isEmpty)
    }

    @Test func whatMakesNoSenseIsRefusedAndChangesNothing() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-1", .blocks, "T-2")

        await #expect(throws: CommandError.item(path: "others[1]", name: "T-1", error: .validation(
            field: "others", message: "A Task cannot have a Relation to itself."))) {
            try await bed.add("T-1", .related, "T-3", "T-1")
        }
        await #expect(throws: CommandError.item(path: "others[0]", name: "T-1", error: .validation(
            field: "others",
            message: "T-1 already blocks T-2, and two Tasks cannot block each other. Remove that Relation first."))) {
            try await bed.add("T-2", .blocks, "T-1")
        }
        await #expect(throws: CommandError.item(path: "others[0]", name: "T-3", error: .notFound(
            "The Relation “T-1 blocks T-3”"))) {
            try await bed.remove("T-1", .blocks, "T-3")
        }
        await #expect(throws: CommandError.validation(field: "others", message: "Give at least one other Task.")) {
            try await bed.add("T-1", .blocks)
        }
        #expect(try await bed.relations("T-1") == ["blocks T-2"])
        #expect(try await bed.relations("T-3").isEmpty)
    }

    @Test func aTaskIsBlockedUntilItsLastBlockerIsClosed() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-1", .blockedBy, "T-2", "T-3")
        #expect(try await bed.isBlocked("T-1"))
        #expect(try await !bed.isBlocked("T-2"))

        try await bed.move("T-2", to: .completed)
        #expect(try await bed.isBlocked("T-1"))
        try await bed.move("T-3", to: .canceled)
        #expect(try await !bed.isBlocked("T-1"))
        #expect(try await bed.relations("T-1") == ["blockedBy T-2", "blockedBy T-3"])

        try await bed.move("T-2", to: .started)
        #expect(try await bed.isBlocked("T-1"))
        try await bed.move("T-1", to: .completed)
        #expect(try await !bed.isBlocked("T-1"), "Nothing holds up a closed Task.")
    }

    @Test func theTimelineTellsTheChangeFromTheSideOfTheTask() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-1", .blocks, "T-2")
        try await bed.remove("T-1", .blocks, "T-2")

        #expect(try await bed.details("T-1").timeline.items.map(\.text).suffix(2)
            == ["Added the Relation “blocks T-2”", "Removed the Relation “blocks T-2”"])
        #expect(try await bed.details("T-2").timeline.items.map(\.text).suffix(2)
            == ["Added the Relation “blocked by T-1”", "Removed the Relation “blocked by T-1”"])
        #expect(try await bed.details("T-3").timeline.items.count == 1)
    }

    @Test func aRelationFollowsATaskToAnotherProject() async throws {
        let bed = try await RelationBed()
        _ = try await bed.commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        try await bed.add("T-1", .blocks, "T-2")

        _ = try await bed.commands.execute(MoveTaskToProject(task: "T-1", projectKey: "WORK"), as: .user)

        #expect(try await bed.relations("T-2") == ["blockedBy WORK-1"])
        #expect(try await bed.isBlocked("T-2"))
        try await bed.remove("T-2", .blockedBy, "T-1")
        #expect(try await bed.relations("WORK-1").isEmpty)
    }
}

/// Relations of Tasks that are deleted, restored, or come back by undo.
struct RelationsOfDeletedTaskTests {
    @Test func aTaskInTrashNeitherShowsNorBlocksAndComesBackWithItsRelations() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-1", .blockedBy, "T-2")

        let deleted = try await bed.commands.execute(DeleteTask(task: "T-2"), as: .user)
        #expect(try await bed.relations("T-1").isEmpty)
        #expect(try await !bed.isBlocked("T-1"))
        await #expect(throws: CommandError.item(
            path: "others[0]", name: "T-2", error: .inTrash("Task T-2 “Two”"))) {
            try await bed.add("T-1", .related, "T-2")
        }

        _ = try await bed.commands.execute(RestoreFromTrash(item: deleted.id), as: .user)
        #expect(try await bed.relations("T-1") == ["blockedBy T-2"])
        #expect(try await bed.isBlocked("T-1"))
    }

    @Test(arguments: [false, true])
    func deletingATaskForGoodTakesItsRelationsAlongAndUndoBringsThemBack(withProject: Bool) async throws {
        let bed = try await RelationBed()
        _ = try await bed.commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        let task = try await bed.create("Plan", in: "WORK")
        try await bed.add("WORK-1", .blocks, "T-1")
        if withProject {
            _ = try await bed.commands.execute(DeleteProject(projectKey: "WORK"), as: .user)
            _ = try await bed.commands.execute(EmptyTrash(), as: .user)
        } else {
            _ = try await bed.commands.execute(DeleteTask(task: "WORK-1"), as: .user)
            _ = try await bed.commands.execute(DeleteFromTrash(item: task.id), as: .user)
        }
        #expect(try await bed.relations("T-1").isEmpty)
        #expect(try await !bed.summary().contains("Relation"))

        try await bed.undo()
        try await bed.undo(2)

        #expect(try await bed.relations("T-1") == ["blockedBy WORK-1"])
    }

    @Test func aRelationCannotComeBackWithoutBothTasks() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-1", .blocks, "T-2")
        try await bed.remove("T-1", .blocks, "T-2")
        let deleted = try await bed.commands.execute(DeleteTask(task: "T-2"), as: .user)
        _ = try await bed.commands.execute(DeleteFromTrash(item: deleted.id), as: .user)

        await #expect(throws: CommandError.cannotUndo("""
            This change can no longer be undone: a Task of the Relation “T-1 blocks T-2” was deleted permanently.
            """)) { try await bed.undo(2) }
        #expect(try await bed.relations("T-1").isEmpty)
    }

    @Test func undoingTheCreationOfATaskDoesNotLoseItsRelations() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-1", .blocks, "T-3")

        await #expect(throws: CommandError.cannotUndo("""
            This change can no longer be undone: the Task has Relations, such as “T-1 blocks T-3”.
            """)) { try await bed.undo(1) }
    }

    @Test func undoCannotMakeTwoTasksBlockEachOther() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-1", .blocks, "T-2")
        try await bed.remove("T-1", .blocks, "T-2")
        try await bed.add("T-2", .blocks, "T-1")

        await #expect(throws: CommandError.cannotUndo(
            "This change can no longer be undone: T-1 and T-2 would block each other.")) { try await bed.undo(1) }
    }
}
