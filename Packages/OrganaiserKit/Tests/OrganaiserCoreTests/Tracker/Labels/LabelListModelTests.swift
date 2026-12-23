import OrganaiserCore
import Testing

/// The list to manage labels in.
@MainActor
struct LabelListModelTests {
    private let commands = makeCommandLayer()

    private func model(from project: Project? = nil) async -> LabelListModel {
        let model = LabelListModel(commands: commands, projectID: project?.id)
        await model.refresh()
        return model
    }

    private func names(_ model: LabelListModel) -> [String] {
        model.groups.map { "\($0.project?.key ?? "shared"): " + $0.labels.map(\.name).joined(separator: ", ") }
    }

    private func project(_ key: String) async throws -> Project {
        try await commands.execute(CreateProject(name: key, key: key), as: .user)
    }

    @Test func labelsAreAddedForAProjectOrForAll() async throws {
        let org = try await project("ORG")
        let model = await model(from: org)
        #expect(model.groups.isEmpty)
        #expect(!model.canAdd)
        model.newName = " Bug "
        await model.add()
        #expect(model.newName.isEmpty)
        model.newProjectID = nil
        model.newName = "Idea"
        await model.add()

        #expect(names(model) == ["shared: Idea", "ORG: Bug"])
        let colors = model.groups.flatMap(\.labels).map(\.color)
        #expect(Set(colors).count == 2)

        model.newName = "idea"
        await model.add()
        #expect(model.errorMessage != nil)
        #expect(model.newName == "idea")
    }

    @Test func aLabelIsRenamedRecoloredAndMoved() async throws {
        let org = try await project("ORG")
        try await commands.label("Bug", .red)
        let model = await model()
        let bug = try #require(model.groups.first?.labels.first)
        await model.recolor(bug, .teal)
        #expect(model.names[bug.id] == "Bug")
        model.names[bug.id] = " Defect "
        await model.saveName(of: bug.id)
        #expect(names(model) == ["shared: Defect"])
        model.names[bug.id] = "  "
        await model.saveName(of: bug.id)
        #expect(model.names[bug.id] == "Defect")
        await model.move(bug, to: org)
        #expect(names(model) == ["ORG: Defect"])
        #expect(model.groups.first?.labels.first?.color == .teal)
        await model.move(try #require(model.groups.first?.labels.first), to: nil)
        #expect(names(model) == ["shared: Defect"])
    }

    @Test func aRefusedChangeShowsWhatIsThereNow() async throws {
        try await commands.label("Bug")
        let model = await model()
        let bug = try #require(model.groups.first?.labels.first)
        _ = try await commands.execute(DeleteLabel(label: "Bug"), as: .agent(name: "Claude"))
        await model.recolor(bug, .teal)
        #expect(model.errorMessage != nil)
        #expect(model.groups.isEmpty)
    }

    @Test func aTakenNameGoesBackAndSaysWhy() async throws {
        try await commands.label("Bug")
        try await commands.label("Idea")
        let model = await model()
        let bug = try #require(model.groups.first?.labels.first { $0.name == "Bug" })
        model.names[bug.id] = "idea"
        await model.saveName(of: bug.id)
        #expect(model.names[bug.id] == "Bug")
        #expect(model.errorMessage != nil)
    }

    @Test func aNameBeingTypedIsNeitherReplacedNorLost() async throws {
        try await commands.label("Bug")
        let model = await model()
        let bug = try #require(model.groups.first?.labels.first)
        #expect(model.unsavedCommands.isEmpty)
        model.names[bug.id] = "Defe"
        model.newName = "Ide"
        _ = try await commands.execute(
            EditLabel(label: bug.id.uuidString, name: "Fault"), as: .agent(name: "Claude"))
        await model.refresh()
        #expect(model.names[bug.id] == "Defe")

        // As the app quits.
        for command in model.unsavedCommands { _ = try await commands.execute(command, as: .user) }
        #expect(names(await self.model()) == ["shared: Defe, Ide"])
    }

    @Test func closingThePageSavesWhatWasTypedAndLeavingTheAppCreatesNothing() async throws {
        try await commands.label("Bug")
        let model = await model()
        let bug = try #require(model.groups.first?.labels.first)
        model.names[bug.id] = "Defect"
        model.newName = "Idea"
        await model.saveChangedTexts()
        #expect(names(model) == ["shared: Defect"])
        #expect(model.newName == "Idea")
        await model.saveTexts()
        #expect(names(model) == ["shared: Defect, Idea"])
        #expect(model.newName.isEmpty && model.unsavedCommands.isEmpty)
    }

    @Test func leavingTheAppInTheMiddleOfARenameKeepsWhatIsTyped() async throws {
        try await commands.label("Bug")
        try await commands.label("Idea")
        let model = await model()
        let idea = try #require(model.groups.first?.labels.first { $0.name == "Idea" })
        for typed in ["Bug ", ""] {  // Taken, on the way to “Bug report”, and empty.
            model.names[idea.id] = typed
            await model.saveChangedTexts()
            #expect(model.names[idea.id] == typed)
            #expect(model.errorMessage == nil)
        }
        #expect(names(model) == ["shared: Bug, Idea"])
        model.names[idea.id] = "Bug report"
        await model.saveChangedTexts()
        #expect(names(model) == ["shared: Bug, Bug report"])
    }

    @Test func aLabelTypedForAProjectThatIsGoneBecomesNoSharedOne() async throws {
        let org = try await project("ORG")
        let model = await model(from: org)
        model.newName = "Bu"
        _ = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)
        await model.refresh()
        await model.saveTexts()
        #expect(model.groups.isEmpty)
    }

    @Test func aDeletedLabelCanBeBroughtBack() async throws {
        try await commands.label("Bug")
        _ = try await commands.execute(CreateTask(title: "One"), as: .user)
        _ = try await commands.execute(
            UpdateTasks([TaskUpdate(task: "T-1", fields: TaskFields(labels: ["Bug"]))]), as: .user)
        let model = await model()
        await model.delete(try #require(model.groups.first?.labels.first))
        #expect(model.groups.isEmpty)
        #expect(model.deleted?.name == "Bug")
        await model.undoDelete()
        #expect(model.deleted == nil)
        #expect(names(model) == ["shared: Bug"])
        #expect(try await commands.labels(of: "T-1") == ["Bug"])

        await model.delete(try #require(model.groups.first?.labels.first))
        model.newName = "Idea"
        await model.add()
        #expect(model.deleted == nil)
    }
}
