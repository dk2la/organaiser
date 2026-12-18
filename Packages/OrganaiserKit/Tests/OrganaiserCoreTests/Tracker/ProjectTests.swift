import Foundation
import OrganaiserCore
import Testing

struct ProjectTests {
    @Test func theUserCreatesAProjectWithANameAndAProjectKey() async throws {
        let commands = makeCommandLayer()

        let project = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)

        #expect(project.name == "Organaiser")
        #expect(project.key == "ORG")
        let projects = try await commands.execute(ListProjects(), as: .user)
        #expect(projects.map(\.key) == ["ORG"])
    }

    @Test func theProjectKeyIsStoredUppercaseAndTheNameTrimmed() async throws {
        let commands = makeCommandLayer()

        let project = try await commands.execute(CreateProject(name: "  Work \n", key: " work "), as: .user)

        #expect(project.name == "Work")
        #expect(project.key == "WORK")
    }

    @Test(arguments: ["", "O", "ORG1", "OR-G", "ÄBC", "ABCDEFGHIJK"])
    func aProjectKeyThatIsNotTwoToTenLettersIsRefused(key: String) async throws {
        let commands = makeCommandLayer()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(CreateProject(name: "Work", key: key), as: .user)
        }

        guard case .validation(field: "key", _) = error else {
            Issue.record("Expected a validation error for the key, got \(String(describing: error))")
            return
        }
        #expect(try await commands.execute(ListProjects(), as: .user).isEmpty)
    }

    @Test func aProjectNeedsAName() async throws {
        let commands = makeCommandLayer()

        await #expect(throws: CommandError.validation(field: "name", message: "A Project needs a name.")) {
            try await commands.execute(CreateProject(name: "  ", key: "ORG"), as: .user)
        }
    }

    @Test(arguments: ["ORG", "org", "Org"])
    func aProjectKeyAlreadyInUseIsRefusedWhateverItsCase(key: String) async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)

        await #expect(throws: CommandError.projectKeyInUse("ORG")) {
            try await commands.execute(CreateProject(name: "Other", key: key), as: .user)
        }

        #expect(try await commands.execute(ListProjects(), as: .user).map(\.name) == ["Organaiser"])
    }

    @Test func theProjectKeyInUseErrorTellsTheUserWhichKey() {
        #expect(CommandError.projectKeyInUse("ORG").localizedDescription
            == "The Project key ORG is already used by another Project.")
    }

    @Test func theNoProjectPrefixCannotBeAProjectKey() async throws {
        // `T` is too short anyway; this guards the rule if the length limit ever changes.
        let commands = makeCommandLayer()

        await #expect(throws: CommandError.self) {
            try await commands.execute(CreateProject(name: "Tasks", key: "T"), as: .user)
        }
    }

    @Test func theUserRenamesAProjectAndItKeepsItsKey() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)

        let renamed = try await commands.execute(RenameProject(projectKey: "org", name: " Organaiser app "), as: .user)

        #expect(renamed.name == "Organaiser app")
        #expect(renamed.key == "ORG")
        #expect(try await commands.execute(ListProjects(), as: .user).map(\.name) == ["Organaiser app"])
    }

    @Test func renamingAnUnknownProjectIsNotFound() async throws {
        let commands = makeCommandLayer()

        await #expect(throws: CommandError.notFound("Project XYZ")) {
            try await commands.execute(RenameProject(projectKey: "XYZ", name: "Anything"), as: .user)
        }
    }

    @Test func renamingToAnEmptyNameIsRefused() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)

        await #expect(throws: CommandError.validation(field: "name", message: "A Project needs a name.")) {
            try await commands.execute(RenameProject(projectKey: "ORG", name: ""), as: .user)
        }
    }

    @Test func projectsAreListedByName() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        _ = try await commands.execute(CreateProject(name: "home", key: "HOME"), as: .user)
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)

        let projects = try await commands.execute(ListProjects(), as: .user)

        #expect(projects.map(\.key) == ["HOME", "ORG", "WORK"])
    }
}
