import Foundation
import OrganaiserCore
import Testing

/// The settings of one Project: every change applies at once.
@MainActor
struct ProjectSettingsModelTests {
    private let commands = makeCommandLayer()

    private func open() async throws -> ProjectSettingsModel {
        let project = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "One", projectKey: "ORG"), as: .user)
        let model = ProjectSettingsModel(commands: commands, projectID: project.id)
        await model.refresh()
        return model
    }

    @Test func itShowsTheProjectWithItsNameAndKeyToEdit() async throws {
        let model = try await open()
        #expect(model.project?.name == "Organaiser")
        #expect(model.name == "Organaiser")
        #expect(model.key.text == "ORG")
        #expect(!model.isGone)
    }

    @Test func aNewNameIsSavedAndAnEmptyOneIsTakenBack() async throws {
        let model = try await open()
        model.name = " Organaiser 2 "
        await model.saveName()
        #expect(model.project?.name == "Organaiser 2")
        #expect(model.name == "Organaiser 2")

        model.name = "  "
        await model.saveName()
        #expect(model.project?.name == "Organaiser 2")
        #expect(model.name == "Organaiser 2")
        #expect(model.errorMessage == nil)
    }

    @Test func leavingTheNameAsItIsChangesNothing() async throws {
        let model = try await open()
        await model.saveName()
        #expect(try await commands.execute(ListActivityLog(), as: .user).first?.commandName == "create_task")
    }

    @Test func aNewKeyIsOnlyTakenWhenAskedForAndTheScreenStaysWithTheProject() async throws {
        let model = try await open()
        #expect(!model.canChangeKey)
        model.key.text = "ogr"
        #expect(model.canChangeKey)
        await model.changeKey()
        #expect(model.project?.key == "OGR")
        #expect(model.key.text == "OGR")
        #expect(!model.canChangeKey)

        // Later settings go to the Project under its new key.
        await model.change { $0.usesEstimates = true }
        #expect(model.project?.usesEstimates == true)
    }

    @Test func aKeyInUseIsRefusedWithAMessageAndStaysInTheField() async throws {
        let model = try await open()
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        model.key.text = "work"
        await model.changeKey()
        #expect(model.project?.key == "ORG")
        #expect(model.key.text == "work")
        #expect(model.errorMessage?.contains("WORK") == true)
    }

    @Test func whatIsBeingTypedSurvivesAChangeFromElsewhere() async throws {
        let model = try await open()
        model.name = "Half a na"
        _ = try await commands.execute(ChangeProjectKey(projectKey: "ORG", newKey: "OGR"), as: .user)
        await model.refresh()
        #expect(model.name == "Half a na")
        #expect(model.key.text == "OGR")
    }

    @Test func aNameBeingTypedIsNeitherReplacedNorLost() async throws {
        let model = try await open()
        #expect(model.unsavedCommands.isEmpty)
        model.name = "Half a na"
        model.key.text = "HALF"
        _ = try await commands.execute(
            RenameProject(projectKey: "ORG", name: "From the Agent"), as: .agent(name: "Claude"))
        await model.refresh()
        #expect(model.name == "Half a na")

        // As the app quits. The key is changed only when asked for.
        #expect(model.unsavedCommands.count == 1)
        for command in model.unsavedCommands { _ = try await commands.execute(command, as: .user) }
        await model.refresh()
        #expect(model.project?.name == "Half a na" && model.project?.key == "ORG")

        model.name = "Whole name"
        await model.saveTexts()
        #expect(model.project?.name == "Whole name" && model.project?.key == "ORG")
        #expect(model.unsavedCommands.isEmpty)
    }

    @Test func leavingTheAppWithAnEmptyNameLeavesItEmpty() async throws {
        let model = try await open()
        model.name = ""
        await model.saveChangedTexts()
        #expect(model.name.isEmpty && model.errorMessage == nil)
        await model.saveName()
        #expect(model.name == "Organaiser")
    }

    @Test func estimatesAreSwitchedOnAndTheirScaleIsChosen() async throws {
        let model = try await open()
        #expect(model.project?.estimateSettings == nil)
        await model.change { $0.usesEstimates = true }
        await model.change { $0.estimateScale = .tShirt }
        #expect(model.project?.estimateSettings?.values.map(\.name) == ["XS", "S", "M", "L", "XL"])
    }

    @Test func aProjectThatIsMovedToTrashIsGone() async throws {
        let model = try await open()
        #expect(await model.moveToTrash())
        await model.refresh()
        #expect(model.isGone)
    }
}
