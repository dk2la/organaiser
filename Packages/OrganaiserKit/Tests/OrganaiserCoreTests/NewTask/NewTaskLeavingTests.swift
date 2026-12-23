import Foundation
import OrganaiserCore
import Testing

/// What happens with the text when the dialog is left, and opening it again, also from a draft.
@MainActor
struct NewTaskLeavingTests {
    private let bed = NewTaskTestbed()

    @Test func clickingAwayKeepsTheTextOnThisDevice() async throws {
        let work = try await bed.project("Work", "WORK")
        let model = await bed.open()
        model.title = "Rep"
        try await model.set(.project, typing: "work")
        model.leave()
        #expect(model.isClosed)
        #expect(try await bed.drafts().isEmpty)

        // What was left counts more than the view the dialog is opened in.
        let next = await bed.open(.new(TaskFields(priority: .high)))
        #expect(next.isRestored)
        #expect(next.title == "Rep")
        #expect(next.values?.project == work)
        #expect(next.values?.priority == nil)

        await next.startOver()
        #expect(!next.isRestored)
        #expect(next.title.isEmpty)
        #expect(next.values?.priority == .high)
        #expect(bed.store.load() == nil)
    }

    @Test func theTextIsKeptWithEveryChangeInCaseTheAppQuits() async throws {
        let model = await bed.open()
        model.title = "Rep"
        #expect(bed.store.load()?.task.title == "Rep")
        model.title = ""
        #expect(bed.store.load() == nil)
        let subtask = model.addSubtask()
        #expect(bed.store.load() == nil)
        model.edit(subtask, title: "Part")
        #expect(bed.store.load() != nil)
    }

    @Test func textTypedBeforeEverythingIsLoadedStays() async throws {
        _ = try await bed.project("Work", "WORK")
        let model = NewTaskModel(
            .new(TaskFields(projectKey: "WORK")), commands: bed.commands, unfinished: bed.store)
        model.title = "Rep"
        model.openMenu = .status
        #expect(model.menuContent == nil)
        await bed.load(model)
        #expect(model.title == "Rep")
        #expect(model.menuContent != nil)
        #expect(model.values?.project?.key == "WORK")
    }

    @Test func escapeClosesWithoutAQuestionWhenThereIsNoText() async throws {
        let model = await bed.open(.new(TaskFields(priority: .high)))
        model.escape()
        #expect(model.isClosed)
    }

    @Test func escapeOffersToSaveADraft() async throws {
        let model = await bed.open(.new(TaskFields(priority: .high)))
        model.title = "Report"
        model.escape()
        #expect(model.isAskingToSaveDraft)
        #expect(!model.isClosed)
        #expect(!model.canCreate)
        model.escape()
        #expect(!model.isAskingToSaveDraft)
        #expect(model.title == "Report")

        model.escape()
        await model.saveDraft()
        #expect(model.isClosed)
        #expect(bed.store.load() == nil)
        let draft = try #require(try await bed.drafts().first)
        #expect(draft.task.title == "Report")
        #expect(draft.task.fields.priority == .high)
    }

    @Test func discardingForgetsTheText() async throws {
        let model = await bed.open()
        model.title = "Report"
        model.escape()
        model.discard()
        #expect(model.isClosed)
        #expect(bed.store.load() == nil)
        #expect(try await bed.drafts().isEmpty)
    }

    // MARK: Drafts

    private func draft(_ title: String, _ fields: TaskFields = TaskFields()) async throws -> SavedDraft {
        try #require(try await bed.commands.execute(SaveDraft(NewTask(title: title, fields: fields)), as: .user))
    }

    @Test func creatingFromADraftRemovesIt() async throws {
        let model = await bed.open(.draft(try await draft("Report", TaskFields(priority: .high))))
        #expect(model.title == "Report")
        #expect(!model.isRestored)
        model.title = "Quarterly report"
        await model.create()
        #expect(try await bed.tasks() == ["Quarterly report"])
        #expect(try await bed.details("T-1").task.priority == .high)
        #expect(try await bed.drafts().isEmpty)
    }

    @Test func aDraftIsAskedAboutOnlyWhenItChanged() async throws {
        let saved = try await draft("Report")
        let unchanged = await bed.open(.draft(saved))
        unchanged.escape()
        #expect(unchanged.isClosed)
        #expect(bed.store.load() == nil)

        let changed = await bed.open(.draft(saved))
        changed.title = "Report 2"
        changed.escape()
        await changed.saveDraft()
        #expect(try await bed.drafts().map(\.task.title) == ["Report 2"])
        #expect(try await bed.drafts().first?.id == saved.id)
    }

    @Test func aDraftSaysWhatIsGoneFromIt() async throws {
        try await bed.commands.label("Bug")
        _ = try await draft("Report", TaskFields(priority: .high, labels: ["Bug"]))
        _ = try await bed.commands.execute(DeleteLabel(label: "Bug"), as: .user)
        let draft = try #require(try await bed.drafts().first)
        #expect(draft.leftOut == ["Labels"])
        let model = await bed.open(.draft(draft))
        #expect(model.leftOut == ["Labels"])
        #expect(model.values?.priority == .high)
        await model.create()
        #expect(model.isClosed)
    }

    @Test func aDraftKeepsWhatTheDialogDoesNotShow() async throws {
        let note = try await bed.commands.execute(CreateNote(title: "Plan"), as: .user)
        let part = NewTask(title: "Part", fields: TaskFields(priority: .low), subtasks: [NewTask(title: "Detail")])
        let saved = try #require(try await bed.commands.execute(
            SaveDraft(NewTask(title: "Report", note: note.id, subtasks: [part])), as: .user))
        let model = await bed.open(.draft(saved))
        model.title = "Report!"
        await model.create()
        let details = try await bed.details("T-1")
        #expect(details.note?.id == note.id)
        #expect(try await bed.details("T-2").task.priority == .low)
        #expect(try await bed.details("T-2").subtasks.map(\.title) == ["Detail"])
    }

    @Test func openingADraftDoesNotLoseOtherTextLeftEarlier() async throws {
        let saved = try await draft("Report")
        let left = await bed.open()
        left.title = "Buy milk"
        left.leave()

        let model = await bed.open(.draft(saved))
        #expect(model.title == "Report")
        #expect(Set(try await bed.drafts().map(\.task.title)) == ["Report", "Buy milk"])
        #expect(bed.store.load() == nil)

        // The same draft opens as it was left.
        model.title = "Report 2"
        model.leave()
        let again = await bed.open(.draft(saved))
        #expect(again.title == "Report 2")
        #expect(again.isRestored)
        await again.startOver()
        #expect(again.title == "Report")
    }

    /// The sheet of the iPhone can be swiped away only while that loses nothing.
    @Test func theDialogCannotBeSwipedAwayWhileItHoldsTheOnlyCopy() async throws {
        let saved = try await draft("Report")
        let left = await bed.open()
        left.title = "Buy milk"
        #expect(left.canLeave)
        left.leave()

        // The text left earlier is not a draft yet, so the device has no room for a second one.
        let model = NewTaskModel(.draft(saved), commands: bed.commands, unfinished: bed.store)
        #expect(model.canLeave)
        model.title = "Report 2"
        #expect(!model.canLeave)
        model.leave()
        #expect(!model.isClosed)
        #expect(model.isAskingToSaveDraft)
        model.keepWriting()
        await bed.load(model)
        #expect(model.canLeave)
    }

    // MARK: From the Tracker

    @Test func theViewAndTheGroupFillTheDialogIn() async throws {
        let work = try await bed.project("Work", "WORK")
        let tracker = TrackerModel(commands: bed.commands)
        await tracker.refresh()
        #expect(tracker.newTaskFields().plannedDate == bed.friday)

        tracker.open(.project(work.id))
        tracker.switchLayout()
        await tracker.refresh()
        let column = try #require(tracker.groups.first { $0.name == "In Progress" })
        let plain = await bed.open(.new(tracker.newTaskFields()))
        #expect(plain.values?.project == work)
        #expect(plain.values?.status.name == "Backlog")
        let inColumn = await bed.open(.new(tracker.newTaskFields(in: column)))
        #expect(inColumn.values?.project == work)
        #expect(inColumn.values?.status.name == "In Progress")
    }
}
