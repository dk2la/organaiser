import Foundation
import OrganaiserCore
import Testing

/// Creating, renaming, recoloring and deleting labels.
struct LabelEditingTests {
    @Test func aLabelHasANameAndAColorAndIsSharedOrBelongsToAProject() async throws {
        let commands = makeCommandLayer()
        let project = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)

        let shared = try await commands.label(" Bug ", .red)
        let own = try await commands.label("Design", in: "org")

        #expect(shared.name == "Bug")
        #expect(shared.color == .red)
        #expect(shared.projectID == nil)
        #expect(own.color == .gray)
        #expect(own.projectID == project.id)
        #expect(try await commands.execute(ListLabels(), as: .user) == [shared, own])
    }

    @Test func aProjectIsListedWithTheSharedLabelsAndItsOwn() async throws {
        let commands = try await CommandLayer.withLabels()
        let work = try await commands.execute(ListProjects(), as: .user)[1]

        let labels = try await commands.execute(ListLabels(projectKey: "WORK"), as: .user)

        #expect(labels.map(\.name) == ["Bug", "Design", "Idea"])
        #expect(labels[1].projectID == work.id)
        #expect(try await commands.labelNames() == ["Bug", "ORG Design", "WORK Design", "Idea"])
    }

    @Test func aNameIsUniqueAmongTheSharedLabelsAndWithinAProject() async throws {
        let commands = try await CommandLayer.withLabels()

        await #expect(throws: CommandError.validation(
            field: "name", message: "There is already a shared label named “Bug”.")) { try await commands.label("bug") }
        await #expect(throws: CommandError.validation(
            field: "name", message: "There is already a label named “Design” in Project ORG.")) {
            try await commands.label("DESIGN", in: "ORG")
        }
        await #expect(throws: CommandError.validation(
            field: "name", message: "There is already a shared label named “Bug”.")) {
            try await commands.execute(EditLabel(label: "Idea", name: "Bug"), as: .user)
        }
        await #expect(throws: CommandError.validation(field: "name", message: "A label needs a name.")) {
            try await commands.label("  ")
        }
        // A Project can have its own label with the name of a shared one.
        try await commands.label("Bug", in: "ORG")
        #expect(try await commands.labelNames().count == 5)
    }

    @Test func aLabelIsRenamedAndRecoloredOnEveryTask() async throws {
        let commands = try await CommandLayer.withLabels()
        _ = try await commands.execute(CreateTask(title: "Fix", labels: ["Bug"]), as: .user)

        let renamed = try await commands.execute(EditLabel(label: "bug", name: "Defect"), as: .user)
        let recolored = try await commands.execute(
            EditLabel(label: renamed.id.uuidString, color: .orange), as: .user)
        _ = try await commands.execute(EditLabel(label: "Defect", name: "DEFECT"), as: .user)

        #expect(renamed.color == .red)
        #expect(recolored.name == "Defect")
        #expect(recolored.color == .orange)
        #expect(try await commands.labels(of: "T-1") == ["DEFECT"])
        #expect(try await commands.lastEntry().summary == "Changed Label “DEFECT”")
    }

    @Test func aLabelOfAProjectIsNamedWithItsProject() async throws {
        let commands = try await CommandLayer.withLabels()

        _ = try await commands.execute(EditLabel(label: "Design", name: "Look", projectKey: "WORK"), as: .user)

        #expect(try await commands.labelNames() == ["Bug", "ORG Design", "Idea", "WORK Look"])
        await #expect(throws: CommandError.validation(field: "label", message: """
            There is no shared label “Design”. The labels are “Bug”, “Idea”. Give projectKey for a label of a Project.
            """)) { try await commands.execute(DeleteLabel(label: "Design"), as: .user) }
    }

    @Test func deletingALabelKeepsItsTasksAndUndoPutsItBackOnThem() async throws {
        let commands = try await CommandLayer.withLabels()
        for title in ["One", "Two"] {
            _ = try await commands.execute(CreateTask(title: title, labels: ["Bug", "Idea"]), as: .user)
        }
        _ = try await commands.execute(DeleteTask(task: "T-2"), as: .user)

        try await commands.execute(DeleteLabel(label: "Bug"), as: .user)
        let entry = try await commands.lastEntry()

        #expect(entry.summary == "Removed Label “Bug”")
        #expect(try await commands.labelNames() == ["ORG Design", "WORK Design", "Idea"])
        #expect(try await commands.labels(of: "T-1") == ["Idea"])

        // Changing the Tasks meanwhile does not get in the way.
        _ = try await commands.execute(EditTask(task: "T-1", title: "First"), as: .user)
        _ = try await commands.execute(RestoreFromTrash(item: try await commands.trashed("Two")), as: .user)
        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        #expect(try await commands.labels(of: "T-1") == ["Bug", "Idea"])
        #expect(try await commands.labels(of: "T-2") == ["Bug", "Idea"])
    }

    @Test func undoIsRefusedWhenItWouldGiveTwoLabelsTheSameName() async throws {
        let commands = try await CommandLayer.withLabels()
        try await commands.execute(DeleteLabel(label: "Bug"), as: .user)
        let deletion = try await commands.lastEntry()
        try await commands.label("bug")

        await #expect(throws: CommandError.cannotUndo(
            "This change can no longer be undone: two shared labels would be named “Bug”.")) {
            try await commands.execute(UndoChange(entryID: deletion.id), as: .user)
        }
    }

    @Test func undoIsRefusedWhenATaskWouldGetALabelThatIsGone() async throws {
        let commands = try await CommandLayer.withLabels()
        _ = try await commands.execute(CreateTask(title: "Fix", labels: ["Bug"]), as: .user)
        try await commands.update("T-1", TaskFields(removeLabels: ["Bug"]))
        let removal = try await commands.lastEntry()
        try await commands.execute(DeleteLabel(label: "Bug"), as: .user)
        let deletion = try await commands.lastEntry()

        await #expect(throws: CommandError.cannotUndo(
            "This change can no longer be undone: Task T-1 would get a label that does not exist.")) {
            try await commands.execute(UndoChange(entryID: removal.id), as: .user)
        }
        try await commands.execute(UndoChange(entryID: deletion.id), as: .user)
        try await commands.execute(UndoChange(entryID: removal.id), as: .user)
        #expect(try await commands.labels(of: "T-1") == ["Bug"])
    }

    // MARK: Moving between shared and a Project

    @Test func aLabelMovesToAProjectAndBackWithoutChangingTasks() async throws {
        let commands = try await CommandLayer.withLabels()
        _ = try await commands.execute(CreateTask(title: "Sketch", projectKey: "ORG", labels: ["Idea"]), as: .user)
        _ = try await commands.execute(CreateTask(title: "Letter", labels: ["Idea"]), as: .user)

        let moved = try await commands.execute(EditLabel(label: "Idea", newProjectKey: "org"), as: .user)

        #expect(try await commands.labelNames() == ["Bug", "ORG Design", "WORK Design", "ORG Idea"])
        #expect(try await commands.labels(of: "ORG-1") == ["Idea"])
        // It is a label of another Project now, which this Task cannot have.
        #expect(try await commands.labels(of: "T-1").isEmpty)

        let shared = try await commands.execute(
            EditLabel(label: "Idea", projectKey: "ORG", makesShared: true), as: .user)
        #expect(shared.id == moved.id)
        #expect(shared.projectID == nil)
        #expect(try await commands.labels(of: "T-1") == ["Idea"])
    }

    @Test func movingALabelIsRefusedWhereItsNameIsTaken() async throws {
        let commands = try await CommandLayer.withLabels()
        try await commands.label("Bug", in: "ORG")

        await #expect(throws: CommandError.validation(
            field: "name", message: "There is already a label named “Bug” in Project ORG.")) {
            try await commands.execute(EditLabel(label: "Bug", newProjectKey: "ORG"), as: .user)
        }
        await #expect(throws: CommandError.validation(
            field: "newProjectKey", message: "Give the Project the label moves to or makesShared, not both.")) {
            try await commands.execute(
                EditLabel(label: "Idea", newProjectKey: "ORG", makesShared: true), as: .user)
        }
        // With another name it fits.
        _ = try await commands.execute(EditLabel(label: "Bug", name: "Defect", newProjectKey: "ORG"), as: .user)
        #expect(try await commands.labelNames().contains("ORG Defect"))
        try await commands.undoLastEntry()
        #expect(try await commands.labelNames().prefix(2) == ["Bug", "ORG Bug"])
    }

    // MARK: Projects in Trash

    @Test func theLabelsOfAProjectGoToTrashWithItAndComeBack() async throws {
        let commands = try await CommandLayer.withLabels()
        _ = try await commands.execute(
            CreateTask(title: "Sketch", projectKey: "ORG", labels: ["Design", "Bug"]), as: .user)
        let design = try await commands.execute(ListLabels(projectKey: "ORG"), as: .user)[1]
        let project = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)

        #expect(try await commands.labelNames() == ["Bug", "WORK Design", "Idea"])
        await #expect(throws: CommandError.inTrash("Project ORG “Organaiser”")) {
            try await commands.execute(DeleteLabel(label: design.id.uuidString), as: .user)
        }

        _ = try await commands.execute(RestoreFromTrash(item: project.id), as: .user)
        #expect(try await commands.labels(of: "ORG-1") == ["Bug", "Design"])
    }

    @Test func deletingAProjectForGoodTakesItsLabelsAndUndoBringsThemBack() async throws {
        let commands = try await CommandLayer.withLabels()
        let project = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)

        _ = try await commands.execute(DeleteFromTrash(item: project.id), as: .user)
        #expect(try await commands.lastEntry().summary == "Deleted Project ORG “Organaiser” permanently")
        _ = try await commands.execute(CreateProject(name: "Other", key: "ORG"), as: .user)
        #expect(try await commands.execute(ListLabels(projectKey: "ORG"), as: .user).map(\.name) == ["Bug", "Idea"])
        try await commands.undoLastEntry()

        let deletion = try #require(try await commands.execute(ListActivityLog(), as: .user)
            .first { $0.commandName == "delete_from_trash" })
        try await commands.execute(UndoChange(entryID: deletion.id), as: .user)
        _ = try await commands.execute(RestoreFromTrash(item: project.id), as: .user)
        #expect(try await commands.labelNames().contains("ORG Design"))
    }

    @Test func creatingAProjectCannotBeUndoneWhileItHasLabels() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        let creation = try await commands.lastEntry()
        try await commands.label("Design", in: "ORG")

        await #expect(throws: CommandError.cannotUndo(
            "This change can no longer be undone: the Project still has labels, such as “Design”.")) {
            try await commands.execute(UndoChange(entryID: creation.id), as: .user)
        }
    }

    // MARK: Colors

    @Test func aColorFromALaterVersionIsShownAsGrayAndKept() throws {
        let json = """
            {"id":"8C1E6E0A-0000-4000-8000-000000000001","name":"Bug","color":"ultraviolet","createdAt":0}
            """
        var label = try JSONDecoder().decode(TaskLabel.self, from: Data(json.utf8))

        #expect(label.color == .gray)
        label.name = "Defect"
        #expect(String(bytes: try JSONEncoder().encode(label), encoding: .utf8)?.contains("ultraviolet") == true)
    }
}

private extension CommandLayer {
    func trashed(_ title: String) async throws -> UUID {
        try #require(try await execute(ListTrash(), as: .user).first { $0.title == title }).id
    }
}
