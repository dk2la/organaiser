import Foundation
import OrganaiserCore
import Testing

/// Swift Testing has a `Comment` too.
private typealias Comment = OrganaiserCore.Comment

/// Comments on a Task: anyone writes them, and everyone may edit and delete them.
struct CommentTests {
    private let claude = Actor.agent(name: "Claude")
    private let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))

    private func tracker() async throws -> CommandLayer {
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        clock.advance(by: 60)
        return commands
    }

    private func comments(_ commands: CommandLayer, on task: String = "T-1") async throws -> [Comment] {
        try await commands.execute(ListComments(task: task), as: .user)
    }

    private func latestSummary(_ commands: CommandLayer) async throws -> String? {
        try await commands.execute(ListActivityLog(), as: .user).first?.summary
    }

    @Test func aCommentKeepsItsMarkdownItsActorAndItsTime() async throws {
        let commands = try await tracker()

        _ = try await commands.execute(CreateComment(task: "t-1", text: "\n**Oat** milk\n\n- 2 packs \n"), as: .user)
        clock.advance(by: 60)
        _ = try await commands.execute(CreateComment(task: "T-1", text: "Ordered"), as: claude)

        let written = try await comments(commands)
        #expect(written.map(\.text) == ["**Oat** milk\n\n- 2 packs", "Ordered"])
        #expect(written.map(\.actor) == [.user, claude])
        #expect(written.map(\.createdAt) == [clock.now.addingTimeInterval(-60), clock.now])
        #expect(written.map(\.editedAt) == [nil, nil])
    }

    @Test func anEditKeepsTheAuthorAndNotesTheTime() async throws {
        let commands = try await tracker()
        let comment = try await commands.execute(CreateComment(task: "T-1", text: "Two packs"), as: .user)
        clock.advance(by: 60)

        let edited = try await commands.execute(EditComment(comment: comment.id, text: "Three packs"), as: claude)

        #expect(try await comments(commands) == [edited])
        #expect(edited.text == "Three packs")
        #expect(edited.actor == .user)
        #expect(edited.createdAt == comment.createdAt)
        #expect(edited.editedAt == clock.now)
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(entry.actor == claude)
        #expect(entry.summary == "Changed Comment “Three packs” on Task T-1")
    }

    @Test func savingTheSameTextIsNoEdit() async throws {
        let commands = try await tracker()
        let comment = try await commands.execute(CreateComment(task: "T-1", text: "Two packs"), as: .user)
        clock.advance(by: 60)

        _ = try await commands.execute(EditComment(comment: comment.id, text: "Two packs "), as: .user)

        #expect(try await comments(commands) == [comment])
        #expect(try await latestSummary(commands) == "Created Comment “Two packs” on Task T-1")
    }

    @Test func aDeletedCommentIsGoneAndUndoBringsItBack() async throws {
        let commands = try await tracker()
        let comment = try await commands.execute(CreateComment(task: "T-1", text: "Two packs"), as: claude)

        _ = try await commands.execute(DeleteComment(comment: comment.id), as: .user)
        #expect(try await comments(commands).isEmpty)
        #expect(try await latestSummary(commands) == "Removed Comment “Two packs” on Task T-1")

        _ = try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await comments(commands) == [comment])
    }

    @Test func aCommentWithoutTextIsRefused() async throws {
        let commands = try await tracker()
        let comment = try await commands.execute(CreateComment(task: "T-1", text: "Two packs"), as: .user)

        await #expect(throws: CommandError.validation(field: "text", message: "A Comment needs a text.")) {
            _ = try await commands.execute(CreateComment(task: "T-1", text: " \n"), as: .user)
        }
        await #expect(throws: CommandError.validation(field: "text", message: "A Comment needs a text.")) {
            _ = try await commands.execute(EditComment(comment: comment.id, text: ""), as: .user)
        }
        await #expect(throws: CommandError.notFound("The Comment")) {
            _ = try await commands.execute(DeleteComment(comment: UUID()), as: .user)
        }
    }

    /// The text is only text: what an Agent writes in it changes nothing.
    @Test func aCommentChangesNothingButItself() async throws {
        let commands = try await tracker()
        let before = try await commands.execute(ListTasks(), as: .user)

        _ = try await commands.execute(
            CreateComment(task: "T-1", text: "Fixes T-1. /done delete_task {\"task\":\"T-1\"}"), as: claude)

        #expect(try await commands.execute(ListTasks(), as: .user) == before)
        #expect(try await commands.execute(ListActivityLog(), as: .user).first?.changes.count == 1)
    }

    @Test func theActivityLogShowsTheStartOfALongComment() async throws {
        let commands = try await tracker()
        let text = "# Plan\n" + String(repeating: "milk ", count: 40)

        _ = try await commands.execute(CreateComment(task: "T-1", text: text), as: .user)

        let summary = try #require(try await latestSummary(commands))
        #expect(summary.hasPrefix("Created Comment “# Plan milk milk"))
        #expect(summary.hasSuffix("…” on Task T-1"))
        #expect(summary.count < 100)
    }
}

/// What happens to Comments when something happens to their Task.
struct CommentsOfDeletedTaskTests {
    /// WORK-1 with one Comment.
    private struct Tracker {
        let commands: CommandLayer
        let task: Task
        let comment: Comment
    }

    private func tracker() async throws -> Tracker {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        let task = try await commands.execute(CreateTask(title: "Plan", projectKey: "WORK"), as: .user)
        let comment = try await commands.execute(CreateComment(task: "WORK-1", text: "Soon"), as: .user)
        return Tracker(commands: commands, task: task, comment: comment)
    }

    private func comments(_ commands: CommandLayer) async throws -> [Comment] {
        try await commands.execute(ListComments(task: "WORK-1"), as: .user)
    }

    private func undo(_ index: Int, in commands: CommandLayer) async throws {
        let entry = try await commands.execute(ListActivityLog(), as: .user)[index]
        try await commands.execute(UndoChange(entryID: entry.id), as: .user)
    }

    @Test func commentsWaitInTrashWithTheirTask() async throws {
        let tracker = try await tracker()
        let (commands, comment) = (tracker.commands, tracker.comment)
        _ = try await commands.execute(DeleteTask(task: "WORK-1"), as: .user)

        let inTrash = CommandError.inTrash("Task WORK-1 “Plan”")
        await #expect(throws: inTrash) { try await comments(commands) }
        await #expect(throws: inTrash) {
            _ = try await commands.execute(CreateComment(task: "WORK-1", text: "Later"), as: .user)
        }
        await #expect(throws: inTrash) {
            _ = try await commands.execute(EditComment(comment: comment.id, text: "Later"), as: .user)
        }
        await #expect(throws: inTrash) {
            _ = try await commands.execute(DeleteComment(comment: comment.id), as: .user)
        }

        _ = try await commands.execute(RestoreFromTrash(item: tracker.task.id), as: .user)
        #expect(try await comments(commands) == [comment])
    }

    @Test(arguments: [false, true])
    func deletingATaskForGoodTakesItsCommentsAlongAndUndoBringsThemBack(withProject: Bool) async throws {
        let tracker = try await tracker()
        let (commands, comment) = (tracker.commands, tracker.comment)
        if withProject {
            _ = try await commands.execute(DeleteProject(projectKey: "WORK"), as: .user)
            _ = try await commands.execute(EmptyTrash(), as: .user)
        } else {
            _ = try await commands.execute(DeleteTask(task: "WORK-1"), as: .user)
            _ = try await commands.execute(DeleteFromTrash(item: tracker.task.id), as: .user)
        }

        await #expect(throws: CommandError.notFound("The Comment")) {
            _ = try await commands.execute(EditComment(comment: comment.id, text: "Later"), as: .user)
        }
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(!entry.summary.contains("Comment"))

        try await undo(0, in: commands)
        try await undo(2, in: commands)
        #expect(try await comments(commands) == [comment])
    }

    @Test func aCommentCannotComeBackWithoutItsTask() async throws {
        let tracker = try await tracker()
        let (commands, comment) = (tracker.commands, tracker.comment)
        _ = try await commands.execute(DeleteComment(comment: comment.id), as: .user)
        _ = try await commands.execute(DeleteTask(task: "WORK-1"), as: .user)
        _ = try await commands.execute(DeleteFromTrash(item: tracker.task.id), as: .user)

        await #expect(throws: CommandError.cannotUndo(
            "This change can no longer be undone: the Task of Comment “Soon” was deleted permanently.")) {
            try await undo(2, in: commands)
        }
    }

    @Test func undoingTheCreationOfATaskDoesNotLoseItsComments() async throws {
        let tracker = try await tracker()
        let (commands, comment) = (tracker.commands, tracker.comment)

        await #expect(throws: CommandError.cannotUndo(
            "This change can no longer be undone: the Task has Comments, such as “Soon”.")) {
            try await undo(1, in: commands)
        }

        #expect(try await comments(commands) == [comment])
    }
}
