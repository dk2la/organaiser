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
        #expect(await model.rename(bug, to: "Defect"))
        #expect(await model.rename(bug, to: "  ") == false)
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
