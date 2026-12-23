import Foundation
import OrganaiserCore
import Testing

/// The two switches of a Project: close the parent with its last subtask, and the subtasks with their parent.
struct SubtaskClosingTests {
    /// ORG-1 has ORG-2, with ORG-3 and ORG-4, and ORG-5.
    private func tree(parents: Bool = false, subtasks: Bool = false) async throws -> SubtaskBed {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One", in: "ORG", .tree("Two", .tree("Three"), .tree("Four")), .tree("Five")))
        try await bed.run(SetProjectSettings(projectKey: "org", closesParents: parents, closesSubtasks: subtasks))
        return bed
    }

    private func categories(_ bed: SubtaskBed) async throws -> [StatusCategory] {
        try await bed.categories("ORG-1", "ORG-2", "ORG-3", "ORG-4", "ORG-5")
    }

    @Test func bothAreOffByDefault() async throws {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One", in: "ORG", .tree("Two", .tree("Three"))))

        try await bed.close("ORG-3")
        #expect(try await bed.categories("ORG-1", "ORG-2") == [.backlog, .backlog])
        try await bed.close("ORG-1")

        #expect(try await bed.categories("ORG-1", "ORG-2", "ORG-3") == [.completed, .backlog, .completed])
        let project = try #require(try await bed.commands.execute(ListProjects(), as: .user).first)
        #expect(!project.closesParents)
        #expect(!project.closesSubtasks)
    }

    @Test func aSwitchIsSetOnItsOwnAndUndone() async throws {
        let bed = try await SubtaskBed()

        try await bed.run(SetProjectSettings(projectKey: "ORG", closesParents: true))
        let project = try await bed.run(SetProjectSettings(projectKey: "ORG", closesSubtasks: true))
        #expect(project.closesParents)
        #expect(project.closesSubtasks)
        #expect(try await bed.commands.lastEntry().summary == "Changed the settings of Project ORG “Org”")

        try await bed.undo()
        let undone = try await bed.commands.execute(GetProject(projectKey: "ORG"), as: .user).project
        #expect(undone.closesParents)
        #expect(!undone.closesSubtasks)
    }

    @Test func theLastSubtaskClosesItsParentAtEveryLevel() async throws {
        let bed = try await tree(parents: true)

        try await bed.close("ORG-5", as: .canceled)
        try await bed.close("ORG-3", as: .canceled)
        #expect(try await categories(bed) == [.backlog, .backlog, .canceled, .backlog, .canceled])
        try await bed.run(MoveTask(task: "ORG-4", category: .completed), as: .agent(name: "Claude"))

        #expect(try await categories(bed) == [.completed, .completed, .canceled, .completed, .canceled])
        #expect(try await bed.details("ORG-1").task.doneAt == bed.clock.now)
        let entry = try await bed.commands.lastEntry()
        #expect(entry.commandName == "move_task")
        #expect(entry.actor == .agent(name: "Claude"))
        try await bed.undo()
        #expect(try await categories(bed) == [.backlog, .backlog, .canceled, .backlog, .canceled])
    }

    @Test func aParentIsCanceledWhenNoSubtaskWasCompleted() async throws {
        let bed = try await tree(parents: true)

        try await bed.close("ORG-3", as: .canceled)
        try await bed.run(AddRelation(task: "ORG-4", kind: .duplicateOf, others: ["ORG-5"]))

        #expect(try await bed.categories("ORG-1", "ORG-2") == [.backlog, .canceled])
        #expect(try await bed.commands.statusName(of: "ORG-2") == "Canceled")
        #expect(try await bed.commands.statusName(of: "ORG-4") == "Duplicate")
    }

    @Test func aParentClosesItsOpenSubtasksAtEveryDepth() async throws {
        let bed = try await tree(subtasks: true)
        try await bed.close("ORG-3", as: .canceled)

        try await bed.close("ORG-1")

        #expect(try await categories(bed) == [.completed, .completed, .canceled, .completed, .completed])
        try await bed.undo()
        #expect(try await categories(bed) == [.backlog, .backlog, .canceled, .backlog, .backlog])
        try await bed.close("ORG-1", as: .canceled)
        #expect(try await categories(bed) == [.canceled, .canceled, .canceled, .canceled, .canceled])
    }

    /// Only a Task that closes now takes its subtasks along.
    @Test func subtasksBelowATaskThatWasClosedAlreadyStayOpen() async throws {
        let bed = try await tree()
        try await bed.close("ORG-2")
        try await bed.run(SetProjectSettings(projectKey: "ORG", closesSubtasks: true))

        try await bed.close("ORG-1")

        #expect(try await categories(bed) == [.completed, .completed, .backlog, .backlog, .completed])
    }

    /// Closing the subtasks of one Task can close its parent.
    @Test func bothSwitchesWorkTogether() async throws {
        let bed = try await tree(parents: true, subtasks: true)
        try await bed.close("ORG-5")

        try await bed.close("ORG-2", as: .canceled)

        #expect(try await categories(bed) == [.completed, .canceled, .canceled, .canceled, .completed])
    }

    @Test func markingAParentAsADuplicateCancelsItsSubtasks() async throws {
        let bed = try await tree(parents: true, subtasks: true)

        try await bed.run(AddRelation(task: "ORG-5", kind: .duplicatedBy, others: ["ORG-2", "ORG-3"]))

        #expect(try await bed.commands.statusName(of: "ORG-2") == "Duplicate")
        #expect(try await bed.commands.statusName(of: "ORG-3") == "Duplicate")
        #expect(try await bed.commands.statusName(of: "ORG-4") == "Canceled")
        // It was marked by the user, so it returns to where it was before.
        try await bed.run(RemoveRelation(task: "ORG-3", kind: .duplicateOf, others: ["ORG-5"]))
        #expect(try await bed.commands.statusName(of: "ORG-3") == "Backlog")
    }

    /// Whatever the call says itself counts, in any order.
    @Test(arguments: [false, true])
    func aBulkChangeKeepsTheStatusesItGives(isReversed: Bool) async throws {
        let bed = try await tree(parents: true, subtasks: true)
        let updates = [
            TaskUpdate(task: "ORG-1", fields: TaskFields(status: "Done")),
            TaskUpdate(task: "ORG-3", fields: TaskFields(status: "In Progress")),
            TaskUpdate(task: "ORG-5", fields: TaskFields(category: .canceled))
        ]

        try await bed.run(UpdateTasks(isReversed ? updates.reversed() : updates))

        #expect(try await categories(bed) == [.completed, .completed, .started, .completed, .canceled])

        let subtasks = [
            TaskUpdate(task: "ORG-2", fields: TaskFields(status: "In Progress")),
            TaskUpdate(task: "ORG-3", fields: TaskFields(category: .canceled))
        ]
        try await bed.run(UpdateTasks(isReversed ? subtasks.reversed() : subtasks))
        #expect(try await bed.categories("ORG-2", "ORG-3") == [.started, .canceled])
    }

    @Test func aBulkChangeClosesTheParentWhenAllItsSubtasksCloseTogether() async throws {
        let bed = try await tree(parents: true)

        try await bed.update(
            TaskUpdate(task: "ORG-3", fields: TaskFields(category: .canceled)),
            TaskUpdate(task: "ORG-5", fields: TaskFields(category: .canceled)),
            TaskUpdate(task: "ORG-4", fields: TaskFields(category: .completed)))
        #expect(try await categories(bed) == [.completed, .completed, .canceled, .completed, .canceled])
        try await bed.undo()

        try await bed.run(ReorderTasks(["ORG-3", "ORG-4"], to: .top, set: TaskFields(category: .completed)))
        #expect(try await bed.categories("ORG-1", "ORG-2") == [.backlog, .completed])
    }

    /// A Task closes by the rules of its own Project; one without a Project never does by itself.
    @Test func theProjectOfTheTaskThatWouldCloseDecides() async throws {
        let bed = try await SubtaskBed()
        try await bed.run(SetProjectSettings(projectKey: "ORG", closesParents: true, closesSubtasks: true))
        try await bed.create(.tree("One", in: "ORG", .tree("Work", in: "WORK", .tree("Org", in: "ORG")), .tree("Two")))
        try await bed.create(.tree("Loose", .tree("Three", in: "ORG")))

        try await bed.close("ORG-2")
        #expect(try await bed.categories("WORK-1") == [.backlog])
        try await bed.close("ORG-1")
        #expect(try await bed.categories("WORK-1", "ORG-3") == [.backlog, .completed])
        try await bed.close("ORG-4")
        #expect(try await bed.categories("T-1") == [.backlog])
    }

    /// As in Linear, reopening one does nothing to the others, and the parent closes again with its last subtask.
    @Test func reopeningASubtaskLeavesItsParentClosed() async throws {
        let bed = try await tree(parents: true, subtasks: true)
        try await bed.close("ORG-1")

        try await bed.close("ORG-3", as: .started)
        #expect(try await categories(bed) == [.completed, .completed, .started, .completed, .completed])
        try await bed.close("ORG-1", as: .unstarted)
        #expect(try await bed.categories("ORG-1", "ORG-2") == [.unstarted, .completed])
        try await bed.close("ORG-3", as: .canceled)
        #expect(try await bed.categories("ORG-1", "ORG-2") == [.unstarted, .completed])
    }

    /// Only closing a subtask closes its parent: not taking the last open one away, nor adding a closed one.
    @Test func otherChangesDoNotCloseAParent() async throws {
        let bed = try await tree(parents: true)
        try await bed.close("ORG-3")

        try await bed.run(DeleteTask(task: "ORG-4"))
        #expect(try await bed.categories("ORG-2") == [.backlog])
        try await bed.create(NewTask(title: "Late", fields: TaskFields(category: .completed, parent: "ORG-2")))
        #expect(try await bed.categories("ORG-2") == [.backlog])
    }

    /// Moving a Status to a closed category closes the Tasks in it, so what closes with them does too.
    @Test func aStatusThatBecomesCompletedClosesTheRelativesOfItsTasks() async throws {
        let parents = try await tree(parents: true)
        let review = try await parents.run(CreateStatus(name: "Review", category: .started, projectKey: "ORG"))
        try await parents.close("ORG-5")
        try await parents.close("ORG-3")
        try await parents.run(MoveTask(task: "ORG-4", statusID: review.id))
        try await parents.run(SetStatusCategory(statusID: review.id, category: .completed))
        #expect(try await categories(parents) == [.completed, .completed, .completed, .completed, .completed])
        #expect(try await parents.commands.statusName(of: "ORG-4") == "Review")
        try await parents.undo()
        #expect(try await parents.categories("ORG-1", "ORG-2", "ORG-4") == [.backlog, .backlog, .started])

        let subtasks = try await tree(subtasks: true)
        let dropped = try await subtasks.run(CreateStatus(name: "Dropped", category: .started, projectKey: "ORG"))
        try await subtasks.run(MoveTask(task: "ORG-2", statusID: dropped.id))
        try await subtasks.run(SetStatusCategory(statusID: dropped.id, category: .canceled))
        #expect(try await categories(subtasks) == [.backlog, .canceled, .canceled, .canceled, .backlog])
    }
}
