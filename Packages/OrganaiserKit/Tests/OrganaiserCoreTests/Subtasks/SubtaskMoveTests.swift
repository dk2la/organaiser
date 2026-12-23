import Foundation
import OrganaiserCore
import Testing

/// Moving a parent to another Project.
struct SubtaskMoveTests {
    /// ORG-1 has ORG-2, which has WORK-1, which has ORG-3.
    private func tree() async throws -> SubtaskBed {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One", in: "ORG", .tree("Two", .tree("Elsewhere", in: "WORK", .tree(
            "Three", in: "ORG")))))
        try await bed.run(CreateProject(name: "Home", key: "HOME"))
        return bed
    }

    @Test func subtasksOfTheSameProjectMoveAlongInOneStep() async throws {
        let bed = try await tree()
        try await bed.run(CreateLabel(name: "Bug", color: .red, projectKey: "ORG"))
        try await bed.run(CreateLabel(name: "bug", color: .blue, projectKey: "HOME"))
        try await bed.run(CreateLabel(name: "Idea", color: .red, projectKey: "ORG"))
        try await bed.run(CreateStatus(name: "Review", category: .started, projectKey: "ORG"))
        try await bed.run(CreateStatus(name: "Review", category: .started, projectKey: "HOME"))
        try await bed.update(TaskUpdate(task: "ORG-3", fields: TaskFields(status: "Review", labels: ["Bug", "Idea"])))

        let moved = try await bed.run(MoveTaskToProject(task: "ORG-1", projectKey: "HOME"))

        #expect(moved.key.description == "HOME-1")
        #expect(try await bed.openKeys() == ["HOME-1", "HOME-2", "HOME-3", "WORK-1"])
        #expect(try await bed.subtasks("HOME-1") == ["HOME-2"])
        #expect(try await bed.subtasks("HOME-2") == ["WORK-1"])
        #expect(try await bed.subtasks("WORK-1") == ["HOME-3"])
        let three = try await bed.details("ORG-3")
        #expect(three.task.key.description == "HOME-3")
        #expect(three.status.name == "Review")
        #expect(three.labels.map(\.name) == ["bug"])
        #expect(try await bed.commands.statusName(of: "HOME-3") == "Review")

        try await bed.undo()
        #expect(try await bed.openKeys() == ["ORG-1", "ORG-2", "ORG-3", "WORK-1"])
        #expect(try await bed.details("ORG-3").labels.map(\.name) == ["Bug", "Idea"])
    }

    @Test func theOrderOfTheSubtasksStays() async throws {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One", in: "ORG", .tree("A"), .tree("B"), .tree("C")))
        try await bed.run(ReorderTasks(["ORG-4"], before: "ORG-2"))

        try await bed.run(MoveTaskToProject(task: "ORG-1", projectKey: "WORK"))

        #expect(try await bed.details("WORK-1").subtasks.map(\.title) == ["C", "A", "B"])
        #expect(try await bed.subtasks("WORK-1") == ["WORK-2", "WORK-3", "WORK-4"])
        try await bed.run(MoveTaskToProject(task: "WORK-1", projectKey: nil))
        #expect(try await bed.subtasks("T-1") == ["T-2", "T-3", "T-4"])
    }

    @Test func movingASubtaskKeepsItsParent() async throws {
        let bed = try await tree()

        try await bed.run(MoveTaskToProject(task: "ORG-2", projectKey: "HOME"))

        #expect(try await bed.parent("HOME-1") == "ORG-1")
        #expect(try await bed.openKeys() == ["HOME-1", "HOME-2", "ORG-1", "WORK-1"])
    }

    /// And takes its own subtasks there, in whatever order the call names them.
    @Test(arguments: [false, true])
    func aSubtaskWithAProjectOfItsOwnInTheSameCallGoesThere(isReversed: Bool) async throws {
        let bed = try await tree()
        let updates = [
            TaskUpdate(task: "ORG-1", fields: TaskFields(projectKey: "HOME")),
            TaskUpdate(task: "ORG-2", clear: [.projectKey])
        ]

        try await bed.run(UpdateTasks(isReversed ? updates.reversed() : updates))

        #expect(try await bed.details("ORG-1").task.key.description == "HOME-1")
        #expect(try await bed.details("ORG-2").task.key.description == "T-1")
        #expect(try await bed.details("ORG-2").task.aliases?.map(\.description) == ["ORG-2"])
        #expect(try await bed.details("ORG-3").task.key.description == "T-2")
    }

    @Test func draggingAParentIntoAnotherProjectMovesItsSubtasksToo() async throws {
        let bed = try await tree()

        try await bed.run(ReorderTasks(["ORG-1", "ORG-2"], to: .top, set: TaskFields(projectKey: "HOME")))

        #expect(try await bed.openKeys() == ["HOME-1", "HOME-2", "HOME-3", "WORK-1"])
        #expect(try await bed.details("ORG-2").task.aliases?.count == 1)
    }

    @Test func aSubtaskInTrashStaysInItsProject() async throws {
        let bed = try await tree()
        let two = try await bed.run(DeleteTask(task: "ORG-2"))

        try await bed.run(MoveTaskToProject(task: "ORG-1", projectKey: "HOME"))
        try await bed.run(RestoreFromTrash(item: two.id))

        #expect(try await bed.parent("ORG-2") == "HOME-1")
    }

    /// Each update means the Task as it was before the call; what follows from the others comes after.
    @Test(arguments: [false, true])
    func aSubtaskThatIsNamedTooIsChangedWhereItWasAndThenMovesAlong(isReversed: Bool) async throws {
        let bed = try await SubtaskBed()
        try await bed.run(CreateStatus(name: "Review", category: .started, projectKey: "ORG"))
        try await bed.create(.tree("One", in: "ORG", .tree("Two")))
        let updates = [
            TaskUpdate(task: "ORG-1", fields: TaskFields(projectKey: "WORK")),
            TaskUpdate(task: "ORG-2", title: "Second", fields: TaskFields(status: "Review"))
        ]

        try await bed.run(UpdateTasks(isReversed ? updates.reversed() : updates))

        #expect(try await bed.openKeys() == ["WORK-1", "WORK-2"])
        #expect(try await bed.details("ORG-2").task.title == "Second")
        #expect(try await bed.commands.statusName(of: "ORG-2") == "In Progress")
    }

    @Test(arguments: [false, true])
    func theParentsAfterTheCallDecideWhatMovesAlong(isReversed: Bool) async throws {
        let bed = try await SubtaskBed()
        try await bed.create(.tree("One", in: "ORG", .tree("Two")), .tree("Three", in: "ORG"))
        let updates = [
            TaskUpdate(task: "ORG-1", fields: TaskFields(projectKey: "WORK")),
            TaskUpdate(task: "ORG-2", clear: [.parent]),
            TaskUpdate(task: "ORG-3", fields: TaskFields(parent: "ORG-1"))
        ]

        try await bed.run(UpdateTasks(isReversed ? updates.reversed() : updates))

        #expect(try await bed.openKeys() == ["ORG-2", "WORK-1", "WORK-2"])
        #expect(try await bed.subtasks("WORK-1") == ["WORK-2"])
    }
}
