import Foundation
import OrganaiserCore
import Testing

/// The subtasks on the open Task.
@MainActor
struct TaskPageSubtaskTests {
    private func page(_ subtasks: String...) async throws -> TaskPageTestbed {
        let page = try await TaskPageTestbed(title: "Trip", projectKey: "ORG")
        for title in subtasks {
            let new = NewTask(title: title, fields: TaskFields(parent: page.id.uuidString))
            _ = try await page.commands.execute(CreateTasks([new]), as: .agent(name: "Claude"))
        }
        await page.model.refresh()
        return page
    }

    @Test func subtasksAreAddedOneAfterAnotherInTheProjectAndWithThePriorityOfTheTask() async throws {
        let page = try await page()
        #expect(!page.model.showsSubtasks)
        await page.model.set(.priority, to: .priority(.high))
        page.model.isAddingSubtask = true
        #expect(page.model.showsSubtasks)
        for title in ["Book the hotel", " - Pack ", " "] {
            page.model.newSubtask = title
            await page.model.addSubtasks()
        }

        #expect(page.model.subtasks.map(\.title) == ["Book the hotel", "- Pack"])
        #expect(page.model.subtasks.map(\.key.description) == ["ORG-2", "ORG-3"])
        let first = try await page.commands.execute(GetTask(task: "ORG-2"), as: .user)
        #expect(first.task.priority == .high)
        #expect(first.parent?.key.description == "ORG-1")
        #expect(page.model.isAddingSubtask)
    }

    @Test func aPastedListBecomesOneSubtaskPerLineInOneChange() async throws {
        let page = try await page()
        page.model.newSubtask = "- Book the hotel\n- [ ] Pack\n\n3. Buy tickets"
        await page.model.addSubtasks()

        #expect(page.model.subtasks.map(\.title) == ["Book the hotel", "Pack", "Buy tickets"])
        #expect(page.model.newSubtask.isEmpty)
        #expect(try await page.changes() == ["create_tasks"])
    }

    @Test func aSubtaskThatCouldNotBeAddedStaysInTheField() async throws {
        let page = try await page()
        await page.store.failNextApply(with: CocoaError(.fileWriteOutOfSpace))
        page.model.newSubtask = "Pack"
        await page.model.addSubtasks()

        #expect(page.model.newSubtask == "Pack")
        #expect(page.model.errorMessage != nil)
    }

    @Test func aTypedSubtaskIsSavedAsThePageCloses() async throws {
        let page = try await page()
        page.model.newSubtask = "Pack"
        #expect(page.model.unsavedCommands.count == 1)
        await page.model.saveTexts()
        #expect(page.model.subtasks.map(\.title) == ["Pack"])
        #expect(page.model.unsavedCommands.isEmpty)
    }

    @Test func leavingTheAppForAMomentCreatesNothingFromHalfTypedTexts() async throws {
        let page = try await page()
        page.model.title.text = "Long trip"
        page.model.newItem = "Tick"
        page.model.newSubtask = "Boo"
        await page.model.saveChangedTexts()
        #expect(try await page.stored().title == "Long trip")
        #expect(page.model.checklist.isEmpty && page.model.subtasks.isEmpty)
        #expect(page.model.newItem == "Tick" && page.model.newSubtask == "Boo")
    }

    @Test func halfTypedTextsAreThereAgainWhenTheAppEndedMeanwhile() async throws {
        let page = try await page()
        let drafts = InMemoryCommentDraftStore()
        func open() async -> TaskPageModel {
            let model = TaskPageModel(commands: page.commands, taskID: page.id, commentDrafts: drafts)
            await model.refresh()
            return model
        }
        let first = await open()
        first.newItem = "Tick"
        first.newSubtask = "Boo"
        #expect(drafts.load(of: page.id) == CommentDrafts())
        await first.saveChangedTexts()
        first.newItem = "Tickets"

        let second = await open()
        #expect(second.newItem == "Tickets" && second.newSubtask == "Boo")
        #expect(second.showsSubtasks)
        await second.saveTexts()
        #expect(second.checklist.map(\.title) == ["Tickets"])
        #expect(second.subtasks.map(\.title) == ["Boo"])

        let third = await open()
        #expect(third.newItem.isEmpty && third.newSubtask.isEmpty)
    }

    @Test func keptTextsThatAreSavedAsTheAppQuitsAreNotThereAgain() async throws {
        let page = try await page()
        let drafts = InMemoryCommentDraftStore()
        func open() async -> TaskPageModel {
            let model = TaskPageModel(commands: page.commands, taskID: page.id, commentDrafts: drafts)
            await model.refresh()
            return model
        }
        let first = await open()
        first.newItem = "Tickets"
        first.newSubtask = "Book"
        first.newComment = "Not sent"
        await first.saveChangedTexts()
        await first.savingBeforeQuitting?()

        let second = await open()
        #expect(second.checklist.map(\.title) == ["Tickets"])
        #expect(second.subtasks.map(\.title) == ["Book"])
        #expect(second.newItem.isEmpty && second.newSubtask.isEmpty)
        #expect(second.newComment == "Not sent")
    }

    @Test func leavingTheFieldOfTheFirstSubtaskEmptyHidesItAgain() async throws {
        let page = try await page()
        page.model.isAddingSubtask = true
        await page.model.leaveNewSubtask()
        #expect(!page.model.showsSubtasks)
        #expect(try await page.changes().isEmpty)
    }

    @Test func subtasksChangePlaces() async throws {
        let page = try await page("One", "Two", "Three")
        let ids = page.model.subtasks.map(\.id)

        #expect(!page.model.canMoveSubtask(ids[0], by: -1))
        #expect(!page.model.canMoveSubtask(ids[2], by: 1))
        await page.model.moveSubtask(ids[0], by: 1)
        #expect(page.model.subtasks.map(\.title) == ["Two", "One", "Three"])
        await page.model.moveSubtask(ids[2], to: ids[1])
        #expect(page.model.subtasks.map(\.title) == ["Three", "Two", "One"])
        await page.model.moveSubtask(ids[2], to: ids[0])
        #expect(page.model.subtasks.map(\.title) == ["Two", "One", "Three"])
    }

    @Test func completedSubtasksCountAsProgress() async throws {
        let page = try await page("One", "Two")
        let first = page.model.subtasks[0].id
        await page.model.setSubtaskCompleted(first, true)
        #expect(page.model.subtaskProgress?.completed == 1)
        #expect(page.model.subtaskProgress?.total == 2)
        await page.model.setSubtaskCompleted(first, false)
        #expect(page.model.subtaskProgress?.completed == 0)
    }

    @Test func aSubtaskIsDetachedFromEitherSide() async throws {
        let page = try await page("One", "Two")
        await page.model.detachSubtask(page.model.subtasks[0].id)
        #expect(page.model.subtasks.map(\.title) == ["Two"])

        let subtask = TaskPageModel(commands: page.commands, taskID: page.model.subtasks[0].id)
        await subtask.refresh()
        #expect(subtask.parent?.title == "Trip")
        await subtask.detach()
        #expect(subtask.parent == nil)
        await page.model.refresh()
        #expect(page.model.subtasks.isEmpty)
    }

    @Test func aPromotedChecklistItemShowsAmongTheSubtasks() async throws {
        let page = try await page("One")
        page.model.newItem = "Two"
        await page.model.addItem()
        await page.model.promoteItem(page.model.checklist[0].id)
        #expect(page.model.checklist.isEmpty)
        #expect(page.model.subtasks.map(\.title) == ["One", "Two"])
    }
}
