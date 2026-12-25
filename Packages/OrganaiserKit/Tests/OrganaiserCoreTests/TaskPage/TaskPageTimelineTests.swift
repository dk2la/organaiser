import Foundation
import OrganaiserCore
import Testing

/// Comments and changes on the open Task.
@MainActor
struct TaskPageTimelineTests {
    private let claude = Actor.agent(name: "Claude")
    private let clock = FixedWallClock(now: day(0, hour: 10))
    private let commands: CommandLayer
    private let drafts = InMemoryCommentDraftStore()

    init() {
        commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
    }

    /// Runs a command a minute after the one before.
    @discardableResult
    private func run<C: Command>(_ command: C, as actor: Actor = .user) async throws -> C.Output {
        clock.advance(by: 60)
        return try await commands.execute(command, as: actor)
    }

    private func page(_ task: String = "T-1") async throws -> TaskPageModel {
        let id = try await commands.execute(GetTask(task: task), as: .user).task.id
        let page = TaskPageModel(commands: commands, taskID: id, commentDrafts: drafts)
        await page.refresh()
        return page
    }

    /// The timeline in words: a Comment in quotes, a change with how often it was made, a fold as its number.
    private func lines(_ page: TaskPageModel) -> [String] {
        page.timelineEntries.map { entry in
            switch entry {
            case .comment(let item): "“\(item.text)”"
            case .change(let item, let count): item.text + (count > 1 ? " ×\(count)" : "")
            case .folded(_, let count): "+\(count)"
            }
        }
    }

    // MARK: Reading

    @Test func aTaskTheUserJustCreatedHasNothingToTell() async throws {
        try await run(CreateTask(title: "Plan"))
        #expect(try await page().timelineEntries.isEmpty)
        try await run(CreateTask(title: "Idea"), as: claude)
        #expect(lines(try await page("T-2")) == ["Created the Task"])
    }

    @Test func aFewChangesShowBetweenTheComments() async throws {
        try await run(CreateTask(title: "Plan"))
        try await run(SetTaskPriority(task: "T-1", priority: .high))
        try await run(CreateComment(task: "T-1", text: "Started"), as: claude)
        try await run(MoveTask(task: "T-1", category: .started), as: .automatic(rule: .gitHub))

        let page = try await page()

        #expect(lines(page) == [
            "Created the Task", "Set the priority to High", "“Started”", "Moved from “Backlog” to “In Progress”"
        ])
        guard case .change(let change, _) = try #require(page.timelineEntries.last)
        else { throw CommandError.notFound("The change") }
        #expect(change.actor == .automatic(rule: .gitHub))
    }

    @Test func manyChangesFoldUpAndOpenOnRequest() async throws {
        try await run(CreateTask(title: "Plan"))
        for number in 1...6 { try await run(EditTask(task: "T-1", title: "Plan \(number)")) }
        try await run(CreateComment(task: "T-1", text: "Hello"))
        for number in 7...12 { try await run(EditTask(task: "T-1", title: "Plan \(number)"), as: claude) }

        let page = try await page()
        #expect(lines(page) == [
            "Created the Task", "+4", "Renamed from “Plan 4” to “Plan 5”", "Renamed from “Plan 5” to “Plan 6”",
            "“Hello”", "+4", "Renamed from “Plan 10” to “Plan 11”", "Renamed from “Plan 11” to “Plan 12”"
        ])

        page.unfold(page.timelineEntries[5].id)
        #expect(lines(page).count == 4 + 1 + 6)
        // It stays open while changes are added.
        try await run(EditTask(task: "T-1", title: "Plan 13"), as: claude)
        await page.refresh()
        #expect(lines(page).count == 4 + 1 + 7)
    }

    @Test func theSameChangeMadeAgainAndAgainIsOneLine() async throws {
        try await run(CreateTask(title: "Plan"))
        for number in 1...5 { try await run(EditTask(task: "T-1", description: "Text \(number)")) }
        try await run(EditTask(task: "T-1", description: "Text"), as: claude)
        let page = try await page()
        #expect(lines(page) == [
            "Created the Task", "Added a description", "Changed the description ×4", "Changed the description"
        ])
    }

    @Test func whatHappenedLongAgoIsLoadedOnRequest() async throws {
        try await run(CreateTask(title: "Plan"))
        for number in 1...505 { try await run(CreateComment(task: "T-1", text: "\(number)")) }
        let page = try await page()
        #expect(page.earlierItemCount == 6)
        #expect(page.timelineEntries.count == 500)
        await page.showEarlierItems()
        #expect(page.earlierItemCount == 0)
        #expect(lines(page).prefix(2) == ["Created the Task", "“1”"])
    }

    // MARK: Writing

    @Test func aCommentIsSentAndTheFieldIsEmpty() async throws {
        try await run(CreateTask(title: "Plan"))
        let page = try await page()
        page.newComment = " "
        #expect(!page.canAddComment)
        page.newComment = "**Done** with the first part\n"
        clock.advance(by: 60)
        await page.addComment()
        #expect(page.newComment.isEmpty)
        #expect(lines(page) == ["Created the Task", "“**Done** with the first part”"])
    }

    @Test func aTypedCommentIsThereWhenThePageOpensAgainAndIsNotSent() async throws {
        try await run(CreateTask(title: "Plan"))
        try await run(CreateTask(title: "Other"))
        let page = try await page()
        page.newComment = "Half a thought"
        await page.saveTexts()
        #expect(page.unsavedCommands.isEmpty)

        let again = try await self.page()
        #expect(again.newComment == "Half a thought")
        #expect(again.timelineEntries.isEmpty)
        #expect(try await self.page("T-2").newComment.isEmpty)
        await again.addComment()
        #expect(try await self.page().newComment.isEmpty)
    }

    @Test func aCommentThatCouldNotBeSentStaysInTheField() async throws {
        let store = InMemoryTrackerStore()
        let bed = CommandLayer(store: store, clock: clock)
        let task = try await bed.execute(CreateTask(title: "Plan"), as: .user)
        let page = TaskPageModel(commands: bed, taskID: task.id)
        await page.refresh()
        await store.failNextApply(with: CocoaError(.fileWriteOutOfSpace))
        page.newComment = "Hello"
        await page.addComment()
        #expect(page.newComment == "Hello")
        #expect(page.errorMessage != nil)
    }

    // MARK: Editing

    @Test func aCommentIsEditedInPlaceOrLeftAsItWas() async throws {
        try await run(CreateTask(title: "Plan"))
        let comment = try await run(CreateComment(task: "T-1", text: "Two packs"))
        let page = try await page()

        page.edit(comment.id)
        #expect(page.isEditing(comment.id))
        #expect(page.text(ofComment: comment.id) == "Two packs")
        page.setText("Three packs", ofComment: comment.id)
        page.cancelEditing(comment.id)
        #expect(lines(page).last == "“Two packs”")

        page.edit(comment.id)
        page.setText("  ", ofComment: comment.id)
        #expect(!page.canSave(comment.id))
        page.setText("Four packs", ofComment: comment.id)
        clock.advance(by: 60)
        await page.save(comment.id)
        #expect(!page.isEditing(comment.id))
        guard case .comment(let item) = try #require(page.timelineEntries.last)
        else { throw CommandError.notFound("The Comment") }
        #expect(item.text == "Four packs")
        #expect(item.editedAt == clock.now)
    }

    @Test func leavingTheFieldOfACommentKeepsWhatWasTyped() async throws {
        try await run(CreateTask(title: "Plan"))
        let comment = try await run(CreateComment(task: "T-1", text: "Two packs"))
        let page = try await page()
        page.edit(comment.id)
        page.leaveEditing(comment.id)
        #expect(!page.isEditing(comment.id))

        page.edit(comment.id)
        page.setText("Three packs", ofComment: comment.id)
        page.leaveEditing(comment.id)
        #expect(page.text(ofComment: comment.id) == "Three packs")
        #expect(lines(page).last == "“Two packs”")
        #expect(try await self.page().text(ofComment: comment.id) == "Three packs")
    }

    @Test func anEditSurvivesLeavingThePageAndAChangeFromElsewhere() async throws {
        try await run(CreateTask(title: "Plan"))
        let comment = try await run(CreateComment(task: "T-1", text: "Two packs"))
        let first = try await page()
        first.edit(comment.id)
        first.setText("Three packs", ofComment: comment.id)

        let page = try await page()
        #expect(page.text(ofComment: comment.id) == "Three packs")
        try await run(EditComment(comment: comment.id, text: "No packs"), as: claude)
        await page.refresh()
        #expect(page.text(ofComment: comment.id) == "Three packs")
        #expect(page.isChangedElsewhere(comment.id))
        await page.save(comment.id)
        #expect(lines(page).contains("“Three packs”"))
        #expect(!(try await self.page()).isEditing(comment.id))
    }

    @Test func theTextOfACommentDeletedElsewhereIsKeptAsANewOne() async throws {
        try await run(CreateTask(title: "Plan"))
        let comment = try await run(CreateComment(task: "T-1", text: "Two packs"))
        let page = try await page()
        page.edit(comment.id)
        page.setText("Three packs", ofComment: comment.id)
        try await run(DeleteComment(comment: comment.id), as: claude)
        await page.refresh()
        #expect(!page.isEditing(comment.id))
        #expect(page.newComment == "Three packs")
    }

    @Test func aCommentIsDeletedAndComesBackWithUndo() async throws {
        try await run(CreateTask(title: "Plan"))
        let comment = try await run(CreateComment(task: "T-1", text: "Two packs"), as: claude)
        let page = try await page()
        await page.delete(comment.id)
        #expect(lines(page) == ["Created the Task", "Deleted the Comment “Two packs”"])
        try await commands.execute(UndoLastChange(), as: .user)
        await page.refresh()
        #expect(lines(page).contains("“Two packs”"))
    }

    @Test func unsentTextIsKeptOnTheDevice() throws {
        let name = "CommentDrafts-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let (task, comment) = (UUID(), UUID())
        let store = UserDefaultsCommentDraftStore(defaults: defaults)
        store.save(CommentDrafts(new: "Hello", edits: [comment: "Edited"]), of: task)
        #expect(UserDefaultsCommentDraftStore(defaults: defaults).load(of: task)
            == CommentDrafts(new: "Hello", edits: [comment: "Edited"]))
        #expect(store.load(of: UUID()) == CommentDrafts())
        // As an earlier version wrote it.
        defaults.set(Data(#"{"new":"Old","edits":[]}"#.utf8), forKey: "commentDrafts.\(task.uuidString)")
        #expect(store.load(of: task) == CommentDrafts(new: "Old"))
        store.save(CommentDrafts(new: " "), of: task)
        #expect(store.load(of: task) == CommentDrafts())
    }
}
