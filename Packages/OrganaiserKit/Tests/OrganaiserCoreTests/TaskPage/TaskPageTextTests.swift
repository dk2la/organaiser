import Foundation
import OrganaiserCore
import Testing

/// The title and the description of the open Task: edited in place, saved when the field is left.
@MainActor
struct TaskPageTextTests {
    @Test func leavingAFieldSavesItAsOneChange() async throws {
        let page = try await TaskPageTestbed(title: "Buy milk")

        for text in ["Buy", "Buy oat", "Buy oat milk"] { page.model.title.text = text }
        #expect(try await page.stored().title == "Buy milk")
        await page.model.saveTitle()

        #expect(try await page.stored().title == "Buy oat milk")
        #expect(try await page.changes() == ["edit_task"])
        #expect(page.model.errorMessage == nil)
    }

    @Test func leavingAFieldThatDidNotChangeSavesNothing() async throws {
        let page = try await TaskPageTestbed(title: "Buy milk", description: "Two bottles")

        page.model.title.text = "Buy milk "
        page.model.description.text = "Two bottles\n"
        await page.model.saveTexts()

        #expect(try await page.changes().isEmpty)
        #expect(page.model.title.text == "Buy milk")
    }

    @Test func returnAndLeavingTheFieldTogetherSaveOnce() async throws {
        let page = try await TaskPageTestbed(title: "Buy milk")
        page.model.title.text = "Buy bread"

        async let first: Void = page.model.saveTitle()
        async let second: Void = page.model.saveTitle()
        _ = await (first, second)

        #expect(try await page.changes() == ["edit_task"])
    }

    @Test func aTitleIsOneLineAndNeverEmpty() async throws {
        let page = try await TaskPageTestbed(title: "Buy milk")

        page.model.title.text = " Buy\nbread \n"
        await page.model.saveTitle()
        #expect(try await page.stored().title == "Buy bread")

        page.model.title.text = "  "
        await page.model.saveTitle()
        #expect(page.model.title.text == "Buy bread")
        #expect(try await page.stored().title == "Buy bread")
    }

    @Test func theDescriptionKeepsItsMarkdownAndCanBeRemoved() async throws {
        let page = try await TaskPageTestbed(title: "Trip")
        let markdown = "# Plan\n\n- [ ] Book the **hotel**\n    - near the sea"

        page.model.description.text = markdown
        await page.model.saveDescription()
        #expect(try await page.stored().description == markdown)

        page.model.description.text = ""
        await page.model.saveDescription()
        #expect(try await page.stored().description == nil)
    }

    @Test func aChangeFromElsewhereShowsInFieldsTheUserIsNotTypingIn() async throws {
        let page = try await TaskPageTestbed(title: "Buy milk")

        try await page.agentEdits(title: "Buy oat milk", description: "From the market")

        #expect(page.model.title.text == "Buy oat milk")
        #expect(page.model.description.text == "From the market")
        #expect(!page.model.title.changedElsewhere)
    }

    @Test func aChangeFromElsewhereKeepsWhatTheUserIsTyping() async throws {
        let page = try await TaskPageTestbed(title: "Buy milk", description: "Two bottles")
        page.model.description.text = "Two bottles of oat milk"

        try await page.agentEdits(title: "Buy milk today", description: "Three bottles")

        #expect(page.model.title.text == "Buy milk today")
        #expect(page.model.description.text == "Two bottles of oat milk")
        #expect(page.model.description.changedElsewhere)

        await page.model.saveDescription()
        #expect(try await page.stored().description == "Two bottles of oat milk")
        #expect(!page.model.description.changedElsewhere)
    }

    @Test func theUserCanTakeTheVersionFromElsewhere() async throws {
        let page = try await TaskPageTestbed(title: "Buy milk", description: "Two bottles")
        page.model.description.text = "Two bottles of oat milk"
        try await page.agentEdits(description: "Three bottles")

        page.model.description.takeStored()
        await page.model.saveDescription()

        #expect(page.model.description.text == "Three bottles")
        #expect(!page.model.description.changedElsewhere)
        #expect(try await page.stored().description == "Three bottles")
    }

    @Test func typingOnWhileTheFieldIsSavedIsKept() async throws {
        let page = try await TaskPageTestbed(title: "Buy milk")
        page.model.title.text = "Buy bread"

        let model = page.model
        let saving = _Concurrency.Task { await model.saveTitle() }
        await _Concurrency.Task.yield()
        page.model.title.text = "Buy bread and butter"
        await saving.value

        #expect(page.model.title.text == "Buy bread and butter")
        #expect(!page.model.title.changedElsewhere)
        await page.model.saveTitle()
        #expect(try await page.stored().title == "Buy bread and butter")
    }

    @Test func aFailedSaveKeepsTheTextAndSaysWhy() async throws {
        let page = try await TaskPageTestbed(title: "Buy milk")
        page.model.title.text = "Buy bread"
        await page.store.failNextApply(with: CocoaError(.fileWriteOutOfSpace))

        await page.model.saveTitle()
        #expect(page.model.title.text == "Buy bread")
        #expect(page.model.errorMessage != nil)

        await page.model.saveTitle()
        #expect(try await page.stored().title == "Buy bread")
        #expect(page.model.errorMessage == nil)
    }

    @Test func leavingTheAppKeepsAnEmptyTitleAndShowsNoError() async throws {
        let page = try await TaskPageTestbed(title: "Buy milk")
        page.model.title.text = ""
        await page.model.saveChangedTexts()
        #expect(page.model.title.text.isEmpty)

        page.model.title.text = "Buy bread "
        await page.store.failNextApply(with: CocoaError(.fileWriteOutOfSpace))
        await page.model.saveChangedTexts()
        #expect(page.model.title.text == "Buy bread " && page.model.errorMessage == nil)
        #expect(try await page.stored().title == "Buy milk")
    }

    @Test func aTitleOfSeveralLinesChangesOnlyWhenItIsEdited() async throws {
        let page = try await TaskPageTestbed(title: "Buy milk")
        _ = try await page.commands.execute(
            EditTask(task: page.id.uuidString, title: "Buy milk\nand bread"), as: .agent(name: "Claude"))
        await page.model.refresh()
        #expect(page.model.unsavedCommands.isEmpty)
        await page.model.saveTexts()
        #expect(try await page.stored().title == "Buy milk\nand bread")
    }

    @Test func theOpenPageFollowsChanges() async throws {
        let page = try await TaskPageTestbed(title: "Buy milk")
        let model = page.model
        let following = _Concurrency.Task { await model.follow() }
        defer { following.cancel() }
        // The page may not listen yet, so change the Task until it notices.
        for number in 1...200 where !model.title.text.hasPrefix("Changed") {
            _ = try await page.commands.execute(
                EditTask(task: page.id.uuidString, title: "Changed \(number)"), as: .agent(name: "Claude"))
            try await _Concurrency.Task.sleep(for: .milliseconds(5))
        }
        #expect(model.title.text.hasPrefix("Changed"))
    }

    @Test func aTaskMovedToTrashElsewhereKeepsTheTypedTextUntilItIsBack() async throws {
        let page = try await TaskPageTestbed(title: "Buy milk")
        page.model.description.text = "Half a thought"
        _ = try await page.commands.execute(DeleteTask(task: page.id.uuidString), as: .agent(name: "Claude"))
        await page.model.refresh()
        #expect(page.model.state == .inTrash)

        await page.model.restore()

        #expect(page.model.state == .shown)
        #expect(page.model.description.text == "Half a thought")
        #expect(!page.model.description.changedElsewhere)
    }

    @Test func aTaskThatDoesNotExistSaysSo() async throws {
        let model = TaskPageModel(commands: makeCommandLayer(), taskID: UUID())
        #expect(model.state == .loading)
        await model.refresh()
        #expect(model.state == .gone)
    }

    @Test func unsavedTextIsAvailableForSavingAsTheAppQuits() async throws {
        let page = try await TaskPageTestbed(title: "Buy milk", description: "Two bottles")
        #expect(page.model.unsavedCommands.isEmpty)

        page.model.description.text = "Three bottles"
        for command in page.model.unsavedCommands { _ = try await page.commands.execute(command, as: .user) }

        #expect(try await page.stored().description == "Three bottles")
        #expect(try await page.stored().title == "Buy milk")
    }
}
