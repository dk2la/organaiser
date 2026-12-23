import Observation
import OrganaiserCore
import Testing

/// The screen that edits a set of Statuses: what it offers for each one, and which set it shows.
@MainActor
struct StatusEditorModelTests {
    private let commands = makeCommandLayer()

    /// The editor of a Project with two Statuses in Started: In Progress and Review.
    private func open() async throws -> StatusEditorModel {
        let project = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateStatus(name: "Review", category: .started, projectKey: "ORG"), as: .user)
        let model = StatusEditorModel(commands: commands, projectID: project.id)
        await model.refresh()
        return model
    }

    private func status(_ name: String, in model: StatusEditorModel) throws -> Status {
        try #require(model.statuses.first { $0.name == name })
    }

    @Test func aStatusMovesOnlyWithinItsCategory() async throws {
        let model = try await open()
        let inProgress = try status("In Progress", in: model)
        let review = try status("Review", in: model)

        #expect(!model.canMove(inProgress, by: -1))
        #expect(model.canMove(inProgress, by: 1))
        #expect(model.canMove(review, by: -1))
        #expect(!model.canMove(review, by: 1))

        await model.move(review, by: -1)
        await model.refresh()
        #expect(model.statuses(in: .started).map(\.name) == ["Review", "In Progress"])
        #expect(model.errorMessage == nil)
    }

    @Test func theOnlyStatusOfACategoryStaysInIt() async throws {
        let model = try await open()
        let toDo = try status("To Do", in: model)
        let review = try status("Review", in: model)

        #expect(!model.canLeaveCategory(toDo))
        #expect(!model.canMove(toDo, by: 1))
        #expect(model.canLeaveCategory(review))

        await model.setCategory(of: review, to: .unstarted)
        await model.refresh()
        #expect(model.canLeaveCategory(toDo))
        #expect(!model.canLeaveCategory(try status("In Progress", in: model)))
    }

    @Test func aStatusThatIsGoneCannotMove() async throws {
        let model = try await open()
        let review = try status("Review", in: model)
        await model.delete(review)
        await model.refresh()

        #expect(!model.canMove(review, by: -1))
        #expect(!model.canMove(review, by: 1))
    }

    @Test func aRefusedNameStaysInItsField() async throws {
        let model = try await open()
        model.newStatusName = "Review"
        await model.createStatus()
        #expect(model.newStatusName == "Review")
        #expect(model.errorMessage != nil)

        model.newStatusName = "Testing"
        await model.createStatus()
        await model.refresh()
        #expect(model.newStatusName.isEmpty)
        #expect(model.errorMessage == nil)
        #expect(model.statuses(in: .started).map(\.name) == ["In Progress", "Review", "Testing"])
    }

    @Test func aStatusIsRenamedAndARefusedNameStaysInItsField() async throws {
        let model = try await open()
        let review = try status("Review", in: model).id
        model.names[review] = " Checking "
        await model.saveName(of: review)
        await model.refresh()
        #expect(model.statuses(in: .started).map(\.name) == ["In Progress", "Checking"])
        #expect(model.names[review] == "Checking")

        model.names[review] = "In Progress"
        await model.saveName(of: review)
        await model.refresh()
        #expect(model.names[review] == "In Progress")
        #expect(model.errorMessage != nil)
        model.names[review] = " "
        await model.saveName(of: review)
        #expect(model.names[review] == "Checking")
    }

    @Test func aNameBeingTypedIsNeitherReplacedNorLost() async throws {
        let model = try await open()
        let review = try status("Review", in: model).id
        #expect(model.unsavedCommands.isEmpty)
        model.names[review] = "Chec"
        model.newStatusName = "Tes"
        model.newStatusCategory = .started
        _ = try await commands.execute(
            RenameStatus(statusID: review, name: "Proofreading"), as: .agent(name: "Claude"))
        await model.refresh()
        #expect(model.names[review] == "Chec")
        #expect(model.unsavedCommands.count == 2)

        await model.saveTexts()
        await model.refresh()
        #expect(model.statuses(in: .started).map(\.name) == ["In Progress", "Chec", "Tes"])
        #expect(model.unsavedCommands.isEmpty)
    }

    @Test func leavingTheAppInTheMiddleOfARenameKeepsWhatIsTyped() async throws {
        let model = try await open()
        let review = try status("Review", in: model).id
        for typed in ["In Progress ", ""] {
            model.names[review] = typed
            await model.saveChangedTexts()
            #expect(model.names[review] == typed)
            #expect(model.errorMessage == nil)
        }
        #expect(model.statuses(in: .started).map(\.name) == ["In Progress", "Review"])
    }

    @Test func aNewStatusBelongsToTheProjectItWasTypedFor() async throws {
        let model = try await open()
        let home = try await commands.execute(CreateProject(name: "Home", key: "HOME"), as: .user).id
        await model.refresh()
        func names(_ key: String?) async throws -> [String] {
            try await commands.execute(ListStatuses(projectKey: key), as: .user).map(\.name)
        }
        model.newStatusName = "Review"
        model.projectID = home
        await model.saveTexts()  // Refused: ORG has one already.
        await model.refresh()
        #expect(model.newStatusName == "Review" && model.errorMessage != nil)
        model.newStatusName = "Testing"
        await model.saveTexts()
        #expect(try await names("ORG").contains("Testing"))
        #expect(try await !names("HOME").contains("Testing"))

        model.newStatusName = "Packing"
        await model.createStatus()
        #expect(try await names("HOME").contains("Packing"))

        // Its Project goes, and what was typed for it with it.
        model.newStatusName = "Ha"
        _ = try await commands.execute(DeleteProject(projectKey: "HOME"), as: .user)
        await model.refresh()
        await model.saveTexts()
        #expect(try await !names(nil).contains("Ha"))
    }

    @Test func aStatusAskedForTwiceAtOnceIsAddedOnce() async throws {
        let model = try await open()
        model.newStatusName = "Testing"
        async let byReturn: Void = model.createStatus()
        async let byClosing: Void = model.createStatus()
        _ = await (byReturn, byClosing)
        #expect(model.errorMessage == nil)
        #expect(model.newStatusName.isEmpty)
    }

    @Test func aProjectThatIsGoneLeavesTheTasksWithoutAProject() async throws {
        let model = try await open()
        _ = try await commands.execute(DeleteProject(projectKey: "ORG"), as: .user)
        await model.refresh()

        #expect(model.projectID == nil)
        #expect(model.statuses == (try await commands.statuses()))
    }

    @Test func statusesOfAProjectThatIsNoLongerChosenAreNotShown() async throws {
        let organaiser = try await open().projectID
        let home = try await commands.execute(CreateProject(name: "Home", key: "HOME"), as: .user).id
        let model = StatusEditorModel(commands: commands, projectID: organaiser)

        let loading = _Concurrency.Task { await model.refresh() }
        // The Projects are there and the Statuses of the first one are being loaded.
        await withCheckedContinuation { loaded in
            withObservationTracking { _ = model.projects } onChange: { loaded.resume() }
        }
        model.projectID = home
        await loading.value
        #expect(model.statuses.isEmpty)

        await model.refresh()
        #expect(!model.statuses.isEmpty)
        #expect(model.statuses.allSatisfy { $0.projectID == home })
    }
}
