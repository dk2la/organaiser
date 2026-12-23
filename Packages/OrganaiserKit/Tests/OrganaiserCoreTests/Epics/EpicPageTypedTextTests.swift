import OrganaiserCore
import Testing

/// What the user is still typing on the page of an epic when an Agent edits it, or when they leave or quit the app.
@MainActor
struct EpicPageTypedTextTests {
    private let commands = makeCommandLayer()

    /// ORG with “Launch” (Alpha, Beta) and “Polish”.
    private func open() async throws -> EpicPageModel {
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        try await commands.epic("Launch", milestones: ["Alpha", "Beta"])
        try await commands.epic("Polish")
        let model = EpicPageModel(commands: commands, epicID: try await commands.epicDetails("Launch").id)
        await model.refresh()
        return model
    }

    private func outline(_ model: EpicPageModel) -> [String] {
        model.stages.map { "\($0.milestone?.milestone.name ?? "-"): " }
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
}
