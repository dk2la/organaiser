import Foundation
import OrganaiserCore
import Testing

/// Labels on Tasks: set as a list, added and removed one by one, and moved between Projects.
struct TaskLabelTests {
    /// Tasks ORG-1 and WORK-1 with their Project's “Design” and “Bug”, and T-1 with “Idea”.
    private func commandsWithTasks() async throws -> CommandLayer {
        let commands = try await CommandLayer.withLabels()
        _ = try await commands.execute(CreateTasks([
            NewTask(title: "One", fields: TaskFields(projectKey: "ORG", labels: ["Design", "Bug"])),
            NewTask(title: "Two", fields: TaskFields(projectKey: "WORK", labels: ["design", "bug"])),
            NewTask(title: "Three", fields: TaskFields(labels: ["Idea"]))
        ]), as: .user)
        return commands
    }

    private func failure(_ fields: TaskFields, clear: [ClearableTaskField]? = nil) async throws -> String? {
        let commands = try await commandsWithTasks()
        let error = await #expect(throws: CommandError.self) {
            try await commands.update("ORG-1", fields, clear: clear)
        }
        return error?.localizedDescription
            .replacingOccurrences(of: "updates[0] (ORG-1): ", with: "")
            .replacingOccurrences(of: " Nothing was changed.", with: "")
    }

    // MARK: Setting

    @Test func aNameMeansTheLabelOfTheTasksProjectOrElseTheSharedOne() async throws {
        let commands = try await commandsWithTasks()

        let one = try await commands.execute(GetTask(task: "ORG-1"), as: .user)
        let two = try await commands.execute(GetTask(task: "WORK-1"), as: .user)

        #expect(one.labels.map(\.name) == ["Bug", "Design"])
        #expect(one.labels.map(\.color) == [.red, .blue])
        #expect(two.labels.map(\.color) == [.red, .green])
        #expect(Set(one.task.labelIDs ?? []) == Set(one.labels.map(\.id)))

        try await commands.label("Bug", .pink, in: "ORG")
        try await commands.update("ORG-1", TaskFields(labels: ["Bug"]))
        #expect(try await commands.execute(GetTask(task: "ORG-1"), as: .user).labels.map(\.color) == [.pink])
    }

    @Test func aListReplacesAllLabelsAndClearRemovesThem() async throws {
        let commands = try await commandsWithTasks()

        try await commands.update("ORG-1", TaskFields(labels: ["Idea", "Bug", "idea"]))
        #expect(try await commands.labels(of: "ORG-1") == ["Bug", "Idea"])
        try await commands.update("ORG-1", TaskFields(labels: []))
        #expect(try await commands.labels(of: "ORG-1").isEmpty)

        let cleared = try await commands.update("WORK-1", TaskFields(), clear: [.labels])
        #expect(cleared.labelIDs == nil)
    }

    @Test func labelsAreAddedToAndRemovedFromSeveralTasksThatHaveDifferentOnes() async throws {
        let commands = try await commandsWithTasks()

        _ = try await commands.execute(UpdateTasks(["ORG-1", "WORK-1", "T-1"].map {
            TaskUpdate(task: $0, fields: TaskFields(addLabels: ["Idea"], removeLabels: ["Bug"]))
        }), as: .user)

        #expect(try await commands.labels(of: "ORG-1") == ["Design", "Idea"])
        #expect(try await commands.labels(of: "WORK-1") == ["Design", "Idea"])
        #expect(try await commands.labels(of: "T-1") == ["Idea"])
        try await commands.undoLastEntry()
        #expect(try await commands.labels(of: "ORG-1") == ["Bug", "Design"])
        #expect(try await commands.labels(of: "T-1") == ["Idea"])
    }

    @Test func removingANameTakesTheLabelOfWhateverProjectTheTaskIsIn() async throws {
        let commands = try await commandsWithTasks()

        _ = try await commands.execute(UpdateTasks(["ORG-1", "WORK-1", "T-1"].map {
            TaskUpdate(task: $0, fields: TaskFields(removeLabels: ["Design"]))
        }), as: .user)

        #expect(try await commands.labels(of: "ORG-1") == ["Bug"])
        #expect(try await commands.labels(of: "WORK-1") == ["Bug"])
        #expect(try await commands.labels(of: "T-1") == ["Idea"])
    }

    @Test func addingALabelTheTaskHasChangesNothing() async throws {
        let commands = try await commandsWithTasks()
        let entry = try await commands.lastEntry()

        try await commands.update("ORG-1", TaskFields(addLabels: ["Bug"], removeLabels: ["Idea"]))

        #expect(try await commands.lastEntry() == entry)
    }

    @Test func aTaskDroppedIntoTheGroupOfAnotherLabelSwapsTheTwo() async throws {
        let commands = try await commandsWithTasks()

        _ = try await commands.execute(
            ReorderTasks(["ORG-1"], after: "T-1", set: TaskFields(addLabels: ["Idea"], removeLabels: ["Bug"])),
            as: .user)

        #expect(try await commands.labels(of: "ORG-1") == ["Design", "Idea"])
    }

    @Test func theActivityLogSaysThatOnlyTheLabelsChanged() async throws {
        let commands = try await commandsWithTasks()

        try await commands.update("T-1", TaskFields(addLabels: ["Bug"]))

        #expect(try await commands.lastEntry().summary == "Changed the labels of Task T-1 “Three”")
    }

    @Test func labelsAreNeverInvented() async throws {
        #expect(try await failure(TaskFields(labels: ["Chore"])) == """
            There is no label “Chore” for Tasks of Project ORG. The labels are “Bug”, “Design”, “Idea”. \
            create_label adds one.
            """)
        #expect(try await failure(TaskFields(addLabels: ["Chore"]))?.contains("“Chore”") == true)
        #expect(try await failure(TaskFields(removeLabels: ["Chore"])) == "There is no label “Chore”.")
        #expect(try await failure(TaskFields(labels: [UUID().uuidString])) != nil)
    }

    @Test func aLabelOfAnotherProjectIsRefused() async throws {
        let commands = try await commandsWithTasks()
        let foreign = try await commands.execute(ListLabels(projectKey: "WORK"), as: .user)[1]

        await #expect(throws: CommandError.item(path: "updates[0]", name: "ORG-1", error: .validation(
            field: "addLabels", message: "“Design” is a label of Project WORK, so only its Tasks can have it."))) {
            try await commands.update("ORG-1", TaskFields(addLabels: [foreign.id.uuidString]))
        }
    }

    @Test func aListAndSingleLabelsTogetherAreRefused() async throws {
        let both = "Give labels, or addLabels and removeLabels, not both."
        #expect(try await failure(TaskFields(labels: ["Bug"], addLabels: ["Idea"])) == both)
        #expect(try await failure(TaskFields(removeLabels: ["Bug"]), clear: [.labels]) == both)
        #expect(try await failure(TaskFields(labels: ["Bug"]), clear: [.labels])
            == "Give labels or clear them, not both.")
        #expect(try await failure(TaskFields(addLabels: ["Bug"], removeLabels: ["bug"]))
            == "“bug” is both added and removed.")
    }

    // MARK: Moving to another Project

    @Test func movingSwapsTheLabelsOfTheOldProjectForThoseWithTheSameName() async throws {
        let commands = try await commandsWithTasks()
        try await commands.label("Sync", in: "ORG")
        try await commands.update("ORG-1", TaskFields(addLabels: ["Sync"]))
        let before = try await commands.execute(GetTask(task: "ORG-1"), as: .user).task

        _ = try await commands.execute(MoveTaskToProject(task: "ORG-1", projectKey: "WORK"), as: .user)

        let moved = try await commands.execute(GetTask(task: "WORK-2"), as: .user)
        #expect(moved.labels.map(\.name) == ["Bug", "Design"])
        #expect(moved.labels.map(\.color) == [.red, .green])
        try await commands.undoLastEntry()
        #expect(try await commands.execute(GetTask(task: "ORG-1"), as: .user).task == before)
        #expect(try await commands.labels(of: "ORG-1") == ["Bug", "Design", "Sync"])
    }

    @Test func aLabelRemovedByAMoveDoesNotComeBackWithTheNextOne() async throws {
        let commands = try await commandsWithTasks()
        try await commands.label("Sync", in: "ORG")
        try await commands.update("ORG-1", TaskFields(labels: ["Sync", "Bug"]))

        _ = try await commands.execute(MoveTaskToProject(task: "ORG-1", projectKey: "WORK"), as: .user)
        _ = try await commands.execute(MoveTaskToProject(task: "ORG-1", projectKey: "ORG"), as: .user)

        #expect(try await commands.labels(of: "ORG-1") == ["Bug"])
    }

    @Test func aSharedLabelWithTheSameNameTakesOverWhenTheNewProjectHasNone() async throws {
        let commands = try await commandsWithTasks()
        try await commands.label("Idea", .purple, in: "ORG")
        try await commands.update("ORG-1", TaskFields(labels: ["Idea", "Design"]))

        try await commands.update("ORG-1", TaskFields(), clear: [.projectKey])

        let labels = try await commands.execute(GetTask(task: "ORG-1"), as: .user).labels
        #expect(labels.map(\.name) == ["Idea"])
        #expect(labels[0].projectID == nil)
    }

    @Test func movingInBulkSwapsLabelsBeforeNewOnesAreSet() async throws {
        let commands = try await commandsWithTasks()

        _ = try await commands.execute(UpdateTasks([
            TaskUpdate(task: "ORG-1", fields: TaskFields(projectKey: "WORK", addLabels: ["Idea"])),
            TaskUpdate(task: "WORK-1", fields: TaskFields(projectKey: "ORG", labels: ["Design"])),
            TaskUpdate(task: "T-1", fields: TaskFields(projectKey: "ORG"))
        ]), as: .user)

        #expect(try await commands.labels(of: "WORK-2") == ["Bug", "Design", "Idea"])
        #expect(try await commands.execute(GetTask(task: "ORG-2"), as: .user).labels.map(\.color) == [.blue])
        #expect(try await commands.labels(of: "ORG-3") == ["Idea"])
        try await commands.undoLastEntry()
        #expect(try await commands.labels(of: "ORG-1") == ["Bug", "Design"])
        #expect(try await commands.labels(of: "WORK-1") == ["Bug", "Design"])
    }

    @Test func tasksOfARestoredProjectMoveLikeAnyOther() async throws {
        let commands = try await commandsWithTasks()
        let project = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)
        _ = try await commands.execute(RestoreFromTrash(item: project.id), as: .user)

        _ = try await commands.execute(MoveTaskToProject(task: "ORG-1", projectKey: "WORK"), as: .user)

        #expect(try await commands.execute(GetTask(task: "WORK-2"), as: .user).labels.map(\.color) == [.red, .green])
    }
}
