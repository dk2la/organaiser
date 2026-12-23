import Foundation
import OrganaiserCore
import Testing

/// Marking a Task as a duplicate, and the reserved Status it moves to.
struct DuplicateTests {
    private func statusName(_ bed: RelationBed, _ task: String) async throws -> String {
        try await bed.commands.statusName(of: task)
    }

    @Test func aDuplicateMovesToItsReservedStatusAndCountsAsCanceled() async throws {
        let bed = try await RelationBed()

        try await bed.add("T-2", .duplicateOf, "T-1")

        let details = try await bed.details("T-2")
        #expect(details.outline == ["duplicateOf T-1"])
        #expect(details.status.name == "Duplicate")
        #expect(details.status.category == .canceled)
        #expect(details.status.isDuplicate)
        #expect(details.task.canceledAt == bed.clock.now)
        #expect(try await bed.relations("T-1") == ["duplicatedBy T-2"])
        #expect(try await statusName(bed, "T-1") == "Backlog")
        #expect(try await bed.summary() == "Added the Relation “T-2 is a duplicate of T-1”")
        #expect(details.timeline.items.last?.text
            == "Moved from “Backlog” to “Duplicate”, added the Relation “duplicate of T-1”")
    }

    @Test func markingSeveralDuplicatesIsOneUndoableStep() async throws {
        let bed = try await RelationBed()
        try await bed.move("T-2", to: .started)
        let before = [try await bed.details("T-2").task, try await bed.details("T-3").task]

        try await bed.add("T-1", .duplicatedBy, "T-2", "T-3")
        #expect(try await bed.relations("T-1") == ["duplicatedBy T-2", "duplicatedBy T-3"])
        #expect(try await statusName(bed, "T-3") == "Duplicate")

        try await bed.undo()
        #expect([try await bed.details("T-2").task, try await bed.details("T-3").task] == before)
        #expect(try await bed.relations("T-1").isEmpty)
    }

    @Test func undoingOneDuplicateLeavesTheStatusToTheOther() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-2", .duplicateOf, "T-1")
        try await bed.add("T-3", .duplicateOf, "T-1")

        try await bed.undo(1)

        #expect(try await statusName(bed, "T-2") == "Backlog")
        #expect(try await statusName(bed, "T-3") == "Duplicate")
    }

    @Test func removingTheRelationPutsTheTaskBackWhereItWas() async throws {
        let bed = try await RelationBed()
        try await bed.move("T-2", to: .started)
        try await bed.add("T-2", .duplicateOf, "T-1")

        #expect(try await bed.remove("T-1", .duplicatedBy, "T-2").isEmpty)

        #expect(try await statusName(bed, "T-2") == "In Progress")
        #expect(try await bed.details("T-2").task.canceledAt == nil)
        try await bed.undo()
        #expect(try await statusName(bed, "T-2") == "Duplicate")
        #expect(try await bed.relations("T-2") == ["duplicateOf T-1"])
    }

    @Test func aTaskWhoseEarlierStatusIsGoneReturnsToTheFirstOfItsCategory() async throws {
        let bed = try await RelationBed()
        let review = try await bed.commands.execute(CreateStatus(name: "Review", category: .started), as: .user)
        _ = try await bed.commands.execute(MoveTask(task: "T-2", statusID: review.id), as: .user)
        try await bed.add("T-2", .duplicateOf, "T-1")
        _ = try await bed.commands.execute(DeleteStatus(statusID: review.id), as: .user)

        try await bed.remove("T-2", .duplicateOf, "T-1")

        #expect(try await statusName(bed, "T-2") == "In Progress")
    }

    @Test func aTaskThatWasDoneIsDoneSinceThenAgain() async throws {
        let bed = try await RelationBed()
        try await bed.move("T-2", to: .completed)
        let doneAt = try #require(try await bed.details("T-2").task.doneAt)
        try await bed.add("T-2", .duplicateOf, "T-1")
        bed.clock.advance(by: 19 * 24 * 3_600)
        // Another original changes nothing about it.
        try await bed.add("T-2", .duplicateOf, "T-3")

        try await bed.remove("T-2", .duplicateOf, "T-3")

        let task = try await bed.details("T-2").task
        #expect(try await statusName(bed, "T-2") == "Done")
        #expect(task.doneAt == doneAt)
        #expect(task.canceledAt == nil)
    }

    /// The time belongs to the last marking, not to an earlier one.
    @Test func aTaskMarkedTwiceKeepsTheTimeItWasDoneLast() async throws {
        let bed = try await RelationBed()
        try await bed.move("T-2", to: .completed)
        try await bed.add("T-2", .duplicateOf, "T-1")
        try await bed.move("T-2", to: .started)
        try await bed.move("T-2", to: .completed)
        let doneAt = try await bed.details("T-2").task.doneAt
        try await bed.add("T-2", .duplicateOf, "T-1")

        try await bed.remove("T-2", .duplicateOf, "T-1")

        #expect(try await bed.details("T-2").task.doneAt == doneAt)
    }

    @Test func reopeningADuplicateRemovesTheRelationInTheSameStep() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-2", .duplicateOf, "T-1")
        try await bed.add("T-2", .related, "T-3")

        try await bed.move("T-2", to: .unstarted)
        #expect(try await bed.relations("T-2") == ["related T-3"])
        #expect(try await bed.relations("T-1").isEmpty)

        try await bed.undo()
        #expect(try await bed.relations("T-2") == ["duplicateOf T-1", "related T-3"])
        #expect(try await statusName(bed, "T-2") == "Duplicate")
    }

    @Test func cancelingADuplicateLeavesItWhereItIs() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-2", .duplicateOf, "T-1")
        let status = try await bed.details("T-2").status

        try await bed.move("T-2", to: .canceled)
        // Saving a form that names the Status it already has.
        _ = try await bed.commands.execute(UpdateTasks([
            TaskUpdate(task: "T-2", title: "Same", fields: TaskFields(status: status.id.uuidString))
        ]), as: .user)
        _ = try await bed.commands.execute(MoveTask(task: "T-2", statusID: status.id), as: .user)

        #expect(try await statusName(bed, "T-2") == "Duplicate")
        #expect(try await bed.relations("T-2") == ["duplicateOf T-1"])
    }

    @Test func aDuplicateMovedToAnotherProjectStaysADuplicate() async throws {
        let bed = try await RelationBed()
        _ = try await bed.commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        try await bed.move("T-2", to: .started)
        try await bed.add("T-2", .duplicateOf, "T-1")
        let canceledAt = try await bed.details("T-2").task.canceledAt

        _ = try await bed.commands.execute(MoveTaskToProject(task: "T-2", projectKey: "WORK"), as: .user)
        #expect(try await statusName(bed, "WORK-1") == "Duplicate")
        #expect(try await bed.details("WORK-1").task.canceledAt == canceledAt)
        #expect(try await bed.relations("WORK-1") == ["duplicateOf T-1"])

        try await bed.remove("WORK-1", .duplicateOf, "T-1")
        #expect(try await statusName(bed, "WORK-1") == "In Progress")
    }

    @Test func aTaskHasOneOriginalAndKeepsWhereItWas() async throws {
        let bed = try await RelationBed()
        try await bed.move("T-3", to: .unstarted)
        try await bed.add("T-3", .duplicateOf, "T-1")

        try await bed.add("T-3", .duplicateOf, "T-2")

        #expect(try await bed.relations("T-3") == ["duplicateOf T-2"])
        #expect(try await bed.relations("T-1").isEmpty)
        try await bed.remove("T-3", .duplicateOf, "T-2")
        #expect(try await statusName(bed, "T-3") == "To Do")
        await #expect(throws: CommandError.validation(
            field: "others", message: "A Task is a duplicate of one other Task: give only one.")) {
            try await bed.add("T-3", .duplicateOf, "T-1", "T-2")
        }
    }

    @Test func duplicatesCannotFormALoop() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-2", .duplicateOf, "T-1")
        try await bed.add("T-3", .duplicateOf, "T-2")

        await #expect(throws: CommandError.item(path: "others[0]", name: "T-3", error: .validation(
            field: "others",
            message: "T-3 is itself a duplicate of T-1, directly or through others. Remove that Relation first."))) {
            try await bed.add("T-1", .duplicateOf, "T-3")
        }
    }

    @Test func aDuplicateStaysClosedWhenItsOriginalIsDeletedForGood() async throws {
        let bed = try await RelationBed()
        try await bed.add("T-2", .duplicateOf, "T-1")
        let original = try await bed.commands.execute(DeleteTask(task: "T-1"), as: .user)
        #expect(try await bed.relations("T-2").isEmpty)
        _ = try await bed.commands.execute(DeleteFromTrash(item: original.id), as: .user)

        #expect(try await statusName(bed, "T-2") == "Duplicate")
        try await bed.move("T-2", to: .backlog)
        #expect(try await statusName(bed, "T-2") == "Backlog")
    }
}

/// The reserved Status Duplicate among the other Statuses of its set.
struct DuplicateStatusTests {
    private let defaults = ["Backlog", "To Do", "In Progress", "Done", "Canceled"]
    private let message = "“Duplicate” is a reserved Status: it cannot be renamed, moved, recategorized or deleted."

    /// T-2 is a duplicate; returns its Status.
    private func duplicate(_ bed: RelationBed) async throws -> Status {
        try await bed.add("T-2", .duplicateOf, "T-1")
        return try await bed.details("T-2").status
    }

    @Test func itIsNotOfferedToMoveTasksTo() async throws {
        let bed = try await RelationBed()
        let status = try await duplicate(bed)

        #expect(try await bed.commands.statusNames() == defaults)
        let board = try await bed.commands.execute(ListTasks(.board()), as: .user)
        let task = try #require(board.groups.flatMap(\.tasks).first)
        #expect(board.statuses(for: task).map(\.name) == defaults)

        let field = CommandError.validation(field: "statusID", message: """
            Only a duplicate is in the Status “Duplicate”: use add_relation with duplicateOf and the other Task.
            """)
        await #expect(throws: field) {
            _ = try await bed.commands.execute(MoveTask(task: "T-1", statusID: status.id), as: .user)
        }
        await #expect(throws: CommandError.self) {
            _ = try await bed.commands.execute(
                CreateTasks([NewTask(title: "New", fields: TaskFields(status: "duplicate"))]), as: .user)
        }
    }

    @Test func itShowsOnTheBoardOnlyWhileATaskIsInIt() async throws {
        let bed = try await RelationBed()
        _ = try await bed.commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        _ = try await bed.create("Plan", in: "WORK")
        let names = {
            try await bed.commands.execute(ListTasks(.board(.project("WORK"))), as: .user).groups.map(\.name)
        }
        let filterValues = {
            try await bed.commands.execute(ListTaskProperties(within: .project("WORK")), as: .user)[.status]?
                .options.map(\.name)
        }
        #expect(try await names() == defaults)

        try await bed.add("WORK-1", .duplicateOf, "T-1")
        #expect(try await names() == defaults + ["Duplicate"])
        #expect(try await filterValues() == defaults + ["Duplicate"])
        let project = try await bed.commands.execute(GetProject(projectKey: "WORK"), as: .user)
        #expect(project.statuses.map(\.name) == defaults + ["Duplicate"])

        try await bed.remove("WORK-1", .duplicateOf, "T-1")
        #expect(try await names() == defaults)
        #expect(try await filterValues() == defaults)

        try await bed.add("WORK-1", .duplicateOf, "T-1")
        _ = try await bed.commands.execute(DeleteTask(task: "WORK-1"), as: .user)
        #expect(try await names() == defaults)
    }

    @Test func itsColumnLeavesTheBoardWithItsLastRecentTask() async throws {
        let bed = try await RelationBed()
        _ = try await duplicate(bed)
        bed.clock.advance(by: 8 * 24 * 3_600)

        let board = try await bed.commands.execute(ListTasks(.board(.project(nil))), as: .user)

        #expect(board.groups.map(\.name) == defaults)
        #expect(board.hiddenClosedCount == 1)
    }

    @Test func itCannotBeChanged() async throws {
        let bed = try await RelationBed()
        let status = try await duplicate(bed)
        let refusal = CommandError.validation(field: "statusID", message: message)

        await #expect(throws: refusal) {
            _ = try await bed.commands.execute(RenameStatus(statusID: status.id, name: "Same"), as: .user)
        }
        await #expect(throws: refusal) {
            _ = try await bed.commands.execute(MoveStatus(statusID: status.id, position: 0), as: .user)
        }
        await #expect(throws: refusal) {
            _ = try await bed.commands.execute(SetStatusCategory(statusID: status.id, category: .started), as: .user)
        }
        await #expect(throws: refusal) {
            try await bed.commands.execute(DeleteStatus(statusID: status.id), as: .user)
        }
    }

    @Test func itsNameIsTaken() async throws {
        let bed = try await RelationBed()
        let refusal = CommandError.validation(field: "name", message: "The Status name “Duplicate” is reserved.")

        await #expect(throws: refusal) {
            _ = try await bed.commands.execute(CreateStatus(name: "duplicate ", category: .canceled), as: .user)
        }
        await #expect(throws: refusal) {
            _ = try await bed.commands.execute(RenameStatus(statusID: Status.toDo.id, name: "Duplicate"), as: .user)
        }
    }

    /// The rules for the only and the last Status of a category look past it.
    @Test func aSetStillNeedsACanceledStatusOfItsOwn() async throws {
        let bed = try await RelationBed()
        let status = try await duplicate(bed)

        let only = CommandError.onlyStatusInCategory(name: "Canceled", category: .canceled)
        await #expect(throws: only) {
            try await bed.commands.execute(DeleteStatus(statusID: Status.canceled.id), as: .user)
        }
        await #expect(throws: only) {
            _ = try await bed.commands.execute(
                SetStatusCategory(statusID: Status.canceled.id, category: .completed), as: .user)
        }
        try await bed.move("T-3", to: .canceled)
        #expect(try await bed.commands.statusName(of: "T-3") == "Canceled")

        let wontDo = try await bed.commands.execute(CreateStatus(name: "Won't do", category: .canceled), as: .user)
        #expect(wontDo.position == Status.canceled.position + 1)
        #expect(wontDo.position < status.position)
        try await bed.commands.execute(DeleteStatus(statusID: Status.canceled.id), as: .user)
        #expect(try await bed.commands.statusName(of: "T-3") == "Won't do")
        #expect(try await bed.commands.statusName(of: "T-2") == "Duplicate")
    }

    @Test func aNewProjectGetsNoneUntilItNeedsOne() async throws {
        let bed = try await RelationBed()
        _ = try await duplicate(bed)

        _ = try await bed.commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)

        #expect(try await bed.commands.statusNames("WORK") == defaults)
        let project = try await bed.commands.execute(GetProject(projectKey: "WORK"), as: .user)
        #expect(project.statuses.map(\.name) == defaults)
    }
}
