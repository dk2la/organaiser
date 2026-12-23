import Foundation
import OrganaiserCore
import Testing

/// The page of an epic and the list of a Project's epics. "Now" is Friday, 15 January 2027.
@MainActor
struct EpicPageModelTests {
    private let commands = makeCommandLayer()
    private let friday = Day(year: 2027, month: 1, day: 15)

    /// ORG with “Launch” (Alpha, Beta), “Polish” and “Old”, which is completed.
    private func open(_ epic: String = "Launch") async throws -> EpicPageModel {
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        try await commands.epic("Launch", milestones: ["Alpha", "Beta"])
        try await commands.epic("Old", state: .completed)
        try await commands.epic("Polish")
        let model = EpicPageModel(commands: commands, epicID: try await commands.epicDetails(epic).id)
        await model.refresh()
        return model
    }

    private func list(of model: EpicPageModel) async throws -> EpicListModel {
        let list = EpicListModel(commands: commands, projectID: try #require(model.project?.id))
        await list.refresh()
        return list
    }

    private func task(
        _ title: String, milestone: String? = nil, category: StatusCategory? = nil, estimate: Int? = nil
    ) async throws {
        _ = try await commands.execute(CreateTasks([NewTask(title: title, fields: TaskFields(
            projectKey: "ORG", category: category, estimate: estimate, epic: "Launch", milestone: milestone))]),
            as: .user)
    }

    private func outline(_ model: EpicPageModel) -> [String] {
        model.stages.map { stage in
            let names = stage.tasks.map(\.title).joined(separator: ", ")
            return "\(stage.milestone?.milestone.name ?? "-"): \(names)"
        }
    }

    // MARK: The page

    @Test func theTasksStandUnderTheirMilestonesAndTheRestAtTheEnd() async throws {
        let model = try await open()
        #expect(outline(model) == ["Alpha: ", "Beta: "])
        try await task("Write", milestone: "Beta")
        try await task("Test", milestone: "Beta", category: .completed)
        try await task("Think")
        await model.refresh()
        #expect(outline(model) == ["Alpha: ", "Beta: Test, Write", "-: Think"]
            || outline(model) == ["Alpha: ", "Beta: Write, Test", "-: Think"])
        #expect(model.details?.progress == TaskProgress(completed: 1, total: 3))
        #expect(model.stages[1].milestone?.progress == TaskProgress(completed: 1, total: 2))
    }

    @Test func itsNameAndDescriptionAreSavedWhenTheirFieldsAreLeft() async throws {
        let model = try await open()
        model.name.text = " Launch day "
        await model.saveName()
        #expect(model.details?.epic.name == "Launch day")
        #expect(model.name.text == "Launch day")
        model.description.text = "Ship it."
        await model.saveTexts()
        #expect(try await commands.epicDetails("Launch day").epic.description == "Ship it.")
        model.name.text = ""
        await model.saveName()
        #expect(model.name.text == "Launch day")
    }

    @Test func aTakenNameIsRefusedAndStaysInTheField() async throws {
        let model = try await open()
        model.name.text = "polish"
        await model.saveName()
        #expect(model.errorMessage != nil)
        #expect(model.name.text == "polish")
        #expect(model.details?.epic.name == "Launch")
    }

    @Test func whatIsTypedIsNotLostWhenTheAppQuitsOrAnAgentEdits() async throws {
        let model = try await open()
        #expect(model.unsavedCommands.isEmpty)
        model.description.text = "Half a sen"
        model.newMilestone = "Gam"
        _ = try await commands.execute(
            EditEpic(epic: "Launch", description: "From the Agent"), as: .agent(name: "Claude"))
        await model.refresh()
        #expect(model.description.text == "Half a sen")
        for command in model.unsavedCommands { _ = try await commands.execute(command, as: .user) }
        let saved = try await commands.epicDetails("Launch")
        #expect(saved.epic.description == "Half a sen")
        #expect(saved.milestones.last?.milestone.name == "Gam")
    }

    @Test func leavingThePageAddsTheMilestoneThatWasTyped() async throws {
        let model = try await open()
        model.newMilestone = "Gamma"
        await model.saveTexts()
        #expect(try await commands.epicDetails("Launch").milestones.last?.milestone.name == "Gamma")
    }

    @Test func goingInProgressGivesItAStartDayAndDaysCanBeRemoved() async throws {
        let model = try await open()
        await model.set(state: .inProgress)
        #expect(model.details?.epic.startDay == friday)
        await model.set(targetDay: friday.adding(days: 7))
        await model.set(priority: .high)
        #expect(model.details?.epic.targetDay == friday.adding(days: 7))
        #expect(model.details?.epic.priority == .high)
        await model.set(startDay: nil)
        await model.set(targetDay: nil)
        await model.set(priority: nil)
        #expect(model.details?.epic.startDay == nil)
        #expect(model.details?.epic.targetDay == nil)
        #expect(model.details?.epic.priority == nil)
    }

    @Test func deletingItLeavesItsTasksAndTheePageSaysItIsGone() async throws {
        let model = try await open()
        try await task("Write", milestone: "Beta")
        #expect(await model.delete())
        #expect(model.state == .gone)
        #expect(try await commands.place(of: "ORG-1") == "- / -")
    }

    @Test func aNewTaskFromAMilestoneIsInIt() async throws {
        let model = try await open()
        let beta = try #require(model.details?.milestones.last?.id)
        _ = try await commands.execute(
            CreateTasks([NewTask(title: "Write", fields: model.newTaskFields(in: beta))]), as: .user)
        #expect(try await commands.place(of: "ORG-1") == "Launch / Beta")
    }

    // MARK: Milestones

    @Test func milestonesAreAddedRenamedDatedMovedAndDeleted() async throws {
        let model = try await open()
        model.newMilestone = "Final"
        await model.addMilestone()
        #expect(model.newMilestone.isEmpty)
        #expect(outline(model) == ["Alpha: ", "Beta: ", "Final: "])
        let final = try #require(model.details?.milestones.last?.id)

        #expect(model.canMove(final, by: -1) && !model.canMove(final, by: 1))
        await model.move(final, by: -1)
        #expect(outline(model) == ["Alpha: ", "Final: ", "Beta: "])
        await model.move(final, by: 1)
        #expect(outline(model) == ["Alpha: ", "Beta: ", "Final: "])

        for (typed, name) in [(" Done ", "Done"), (" ", "Done"), ("beta", "Done")] {
            model.milestoneNames[final] = typed
            await model.saveName(of: final)
            #expect(model.milestoneNames[final] == name)
            #expect(model.details?.milestones.last?.milestone.name == name)
        }
        #expect(model.errorMessage != nil)
        await model.set(day: friday, of: final)
        model.milestoneDescriptions[final] = "All of it."
        await model.saveDescription(of: final)
        #expect(model.details?.milestones.last?.milestone.day == friday)
        #expect(model.details?.milestones.last?.milestone.description == "All of it.")
        model.milestoneDescriptions[final] = ""
        await model.saveDescription(of: final)
        #expect(model.details?.milestones.last?.milestone.description == nil)
        await model.set(day: nil, of: final)
        #expect(model.details?.milestones.last?.milestone.day == nil)

        await model.delete(final)
        #expect(outline(model) == ["Alpha: ", "Beta: "])
    }

    @Test func aMilestoneAskedForTwiceAtOnceIsAddedOnceAndARefusedNameStays() async throws {
        let model = try await open()
        model.newMilestone = "Final"
        async let byReturn: Void = model.addMilestone()
        async let byLeaving: Void = model.addMilestone()
        _ = await (byReturn, byLeaving)
        #expect(outline(model) == ["Alpha: ", "Beta: ", "Final: "])
        #expect(model.errorMessage == nil)
        model.newMilestone = "alpha"
        await model.addMilestone()
        #expect(model.newMilestone == "alpha" && model.errorMessage != nil)
    }

    @Test func leavingTheFieldOfADeletedMilestoneIsNoError() async throws {
        let model = try await open()
        let beta = try #require(model.details?.milestones.last?.id)
        model.milestoneNames[beta] = "Gamma"
        await model.delete(beta)
        await model.saveName(of: beta)
        await model.saveDescription(of: beta)
        #expect(model.errorMessage == nil)
    }

    @Test func theTextsOfAMilestoneBeingTypedAreNeitherReplacedNorLost() async throws {
        let model = try await open()
        let beta = try #require(model.details?.milestones.last?.id)
        model.milestoneNames[beta] = "Gam"
        model.milestoneDescriptions[beta] = "Half a sen"
        model.newMilestone = "Del"
        _ = try await commands.execute(
            EditMilestone(milestone: beta.uuidString, name: "Second", description: "From the Agent"),
            as: .agent(name: "Claude"))
        await model.refresh()
        #expect(model.milestoneNames[beta] == "Gam")
        #expect(model.milestoneDescriptions[beta] == "Half a sen")
        #expect(model.unsavedCommands.count == 3)

        // Leaving the app for a moment creates no milestone.
        await model.saveChangedTexts()
        #expect(outline(model) == ["Alpha: ", "Gam: "])
        #expect(model.details?.milestones.last?.milestone.description == "Half a sen")
        #expect(model.newMilestone == "Del")
        await model.saveTexts()
        #expect(outline(model) == ["Alpha: ", "Gam: ", "Del: "])
        #expect(model.unsavedCommands.isEmpty)
    }

    @Test func aHalfTypedMilestoneIsThereAgainWhenTheAppEndedMeanwhile() async throws {
        let id = try await open().epicID
        let drafts = InMemoryCommentDraftStore()
        func reopen() async -> EpicPageModel {
            let model = EpicPageModel(commands: commands, epicID: id, drafts: drafts)
            await model.refresh()
            return model
        }
        let first = await reopen()
        first.newMilestone = "Gam"
        #expect(drafts.load(of: id) == CommentDrafts())
        await first.saveChangedTexts()
        first.newMilestone = "Gamm"

        let second = await reopen()
        #expect(second.newMilestone == "Gamm")
        #expect(outline(second) == ["Alpha: ", "Beta: "])
        await second.saveTexts()
        #expect(outline(second) == ["Alpha: ", "Beta: ", "Gamm: "])
        #expect(await reopen().newMilestone.isEmpty)
    }

    @Test func aKeptMilestoneThatIsAddedAsTheAppQuitsIsNotThereAgain() async throws {
        let id = try await open().epicID
        let drafts = InMemoryCommentDraftStore()
        func reopen() async -> EpicPageModel {
            let model = EpicPageModel(commands: commands, epicID: id, drafts: drafts)
            await model.refresh()
            return model
        }
        let first = await reopen()
        first.newMilestone = "Alpha"
        await first.saveTexts()  // Refused: there is one already.
        let second = await reopen()
        #expect(second.newMilestone == "Alpha")
        // Refused as the app quits, it stays kept.
        await second.savingBeforeQuitting?()
        #expect(await reopen().newMilestone == "Alpha")

        second.newMilestone = "Gamma"
        await second.savingBeforeQuitting?()
        let third = await reopen()
        #expect(outline(third) == ["Alpha: ", "Beta: ", "Gamma: "])
        #expect(third.newMilestone.isEmpty)
        #expect(third.savingBeforeQuitting == nil)
    }

    @Test func leavingTheAppInTheMiddleOfARenameKeepsWhatIsTyped() async throws {
        let model = try await open()
        let beta = try #require(model.details?.milestones.last?.id)
        for typed in ["Alpha ", ""] {  // Taken, on the way to another name, and empty.
            model.milestoneNames[beta] = typed
            await model.saveChangedTexts()
            #expect(model.milestoneNames[beta] == typed)
            #expect(model.errorMessage == nil)
        }
        for typed in ["Polish ", ""] {
            model.name.text = typed
            await model.saveChangedTexts()
            #expect(model.name.text == typed)
            #expect(model.errorMessage == nil)
        }
        #expect(outline(model) == ["Alpha: ", "Beta: "])
        model.milestoneNames[beta] = "Alpha two"
        await model.saveChangedTexts()
        #expect(outline(model) == ["Alpha: ", "Alpha two: "])
    }

    // MARK: The list

    @Test func closedEpicsStandApartAndMovingSkipsThem() async throws {
        let list = try await list(of: open())
        #expect(list.openEpics.map(\.epic.name) == ["Launch", "Polish"])
        #expect(list.closedEpics.map(\.epic.name) == ["Old"])
        let polish = try #require(list.openEpics.last?.id)
        #expect(!list.canMove(polish, by: 1))
        await list.move(polish, by: -1)
        #expect(list.openEpics.map(\.epic.name) == ["Polish", "Launch"])
        await list.move(list.openEpics, from: [0], to: 2)
        #expect(list.openEpics.map(\.epic.name) == ["Launch", "Polish"])
    }

    @Test func anEpicIsCreatedFromItsNameAndDeleted() async throws {
        let list = try await list(of: open())
        list.newName = "Launch"
        #expect(await list.create() == nil)
        #expect(list.errorMessage != nil && list.newName == "Launch")
        list.newName = "Next"
        let id = try #require(await list.create())
        #expect(list.newName.isEmpty && list.errorMessage == nil)
        #expect(list.epics.last?.id == id)
        await list.delete(id)
        #expect(list.epics.count == 3)
    }
}
