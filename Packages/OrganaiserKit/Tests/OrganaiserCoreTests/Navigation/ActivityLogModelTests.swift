@testable import OrganaiserCore
import Testing

/// The Activity log and Trash, driven with the keys as the Mac window drives them.
@MainActor
struct ActivityLogModelTests {
    private let screen = TaskActionsTestbed()
    private let log: ActivityLogModel

    init() async throws {
        log = ActivityLogModel(commands: screen.bed.commands)
        for title in ["One", "Two", "Three"] { try await screen.bed.task(title) }
        await log.refresh()
        screen.navigator.show(.activityLog)
        screen.actions.screen = log
    }

    private func press(_ keys: PressedKey...) async {
        for key in keys { await screen.press(key) }
        await log.settle()
    }

    @Test func theKeysMoveTheHighlightAndStopAtTheEnds() async {
        #expect(log.highlighted == nil)
        await press(.us("j"))
        #expect(log.highlighted == log.entries.first)
        await press(.us("j"), .us(.downArrow), .us("j"))
        #expect(log.highlighted == log.entries.last)
        await press(.us("k"))
        #expect(log.highlighted == log.entries[1])
    }

    @Test func uUndoesTheHighlightedChangeAndNoOther() async throws {
        await press(.us("u"))
        #expect(log.entries.count == 3)
        await press(.us("j"), .us("j"), .us("u"))
        let titles = try await screen.bed.view().groups.flatMap(\.tasks).map(\.title)
        #expect(titles.sorted() == ["One", "Three"])
        #expect(log.errorMessage == nil)
    }

    @Test func thePaletteNamesTheHighlightedChange() async throws {
        await press(.us("j"))
        await screen.openPalette()
        #expect(screen.actions.palette.context == log.entries.first?.summary)
        #expect(screen.entries.first == "Undo This Change")
    }

    @Test func theHighlightOfTheTrackerStaysWhereItWas() async {
        await press(.us("j"))
        #expect(screen.highlighted == nil)
    }
}

@MainActor
struct TrashModelTests {
    private let screen = TaskActionsTestbed()
    private let trash: TrashModel

    init() async throws {
        trash = TrashModel(commands: screen.bed.commands)
        for title in ["One", "Two", "Three"] {
            let task = try await screen.bed.task(title)
            _ = try await screen.bed.commands.execute(DeleteTask(task: task), as: .user)
        }
        await trash.refresh()
        screen.navigator.show(.trash)
        screen.actions.screen = trash
    }

    private func press(_ keys: PressedKey...) async {
        for key in keys { await screen.press(key) }
        await trash.settle()
    }

    @Test func rRestoresTheHighlightedItemAndHighlightsTheNext() async {
        #expect(trash.entries.map(\.title) == ["Three", "Two", "One"])
        await press(.us("j"), .us("j"), .us("r"))
        #expect(trash.entries.map(\.title) == ["Three", "One"])
        #expect(trash.highlighted?.title == "One")
    }

    @Test func deletingForGoodAsksFirst() async throws {
        await press(.us("j"), .us(.delete, [.command]))
        let question = try #require(trash.question)
        #expect(question == .item(trash.entries[0]))
        #expect(trash.entries.count == 3)
        await trash.confirm(question)
        #expect(trash.question == nil)
        #expect(trash.entries.map(\.title) == ["Two", "One"])
    }

    @Test func emptyTrashIsInThePaletteWhileThereIsSomething() async {
        await screen.openPalette()
        #expect(screen.entries.first == "Empty Trash…")
        screen.actions.palette.close()
        screen.actions.perform(.emptyTrash)
        #expect(trash.question == .everything)
        await trash.confirm(.everything)
        #expect(trash.entries.isEmpty)
        #expect(trash.screenActions.isEmpty)
        #expect(trash.highlighted == nil)
    }
}
