import Foundation
import OrganaiserCore
import Testing

/// Saving an unfinished Task for later and creating it from there.
struct TaskDraftTests {
    private let commands = makeCommandLayer()

    @discardableResult
    private func save(_ task: NewTask, over draft: UUID? = nil, as actor: Actor = .user) async throws -> SavedDraft? {
        try await commands.execute(SaveDraft(task, draft: draft), as: actor)
    }

    private func drafts() async throws -> [SavedDraft] {
        try await commands.execute(ListDrafts(), as: .user)
    }

    private func create(_ draft: UUID, _ task: NewTask? = nil) async throws -> Task {
        try await commands.execute(CreateTaskFromDraft(draft: draft, task: task), as: .user)
    }

    /// A Task with everything the dialog can hold, in a new Project WORK.
    private func fullTask() async throws -> NewTask {
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        try await commands.label("Bug")
        try await commands.label("Design", in: "WORK")
        let note = try await commands.execute(CreateNote(title: "Plan"), as: .user)
        return NewTask(title: "Report", note: note.id, fields: TaskFields(
            projectKey: "WORK", status: "In Progress", description: "Q1", priority: .high,
            deadline: .december(20), plannedDate: .december(18), labels: ["Bug", "Design"], agent: "Claude"))
    }

    // MARK: Saving

    @Test func aDraftKeepsEverythingTheDialogHoldsAndTheTaskGetsIt() async throws {
        let draft = try #require(try await save(try await fullTask()))

        let listed = try #require(try await drafts().first)
        #expect(listed == draft)
        #expect(listed.dropped.isEmpty)
        #expect(listed.task.title == "Report")
        #expect(listed.task.fields.projectKey == "WORK")
        #expect(listed.task.fields.description == "Q1")

        let task = try await create(draft.id)
        let details = try await commands.execute(GetTask(task: "WORK-1"), as: .user)
        #expect(details.task == task)
        #expect(details.status.name == "In Progress")
        #expect(details.labels.map(\.name) == ["Bug", "Design"])
        #expect(task.priority == .high)
        #expect(task.deadline == .december(20))
        #expect(task.plannedDate == .december(18))
        #expect(task.agent == "Claude")
        #expect(task.noteID == listed.task.note)
        #expect(try await drafts().isEmpty)
    }

    @Test func savingAgainChangesTheDraft() async throws {
        let first = try #require(try await save(NewTask(title: "One", fields: TaskFields(priority: .low))))
        let second = try #require(try await save(NewTask(title: "Two")))
        #expect(first.id != second.id)

        let changed = try await save(NewTask(title: "One more"), over: first.id)
        #expect(changed?.id == first.id)
        #expect(Set(try await drafts().map(\.task)) == [NewTask(title: "One more"), NewTask(title: "Two")])
        // Saving the same again is no change.
        let last = try await commands.lastEntry()
        try await save(NewTask(title: "One more"), over: first.id)
        #expect(try await commands.lastEntry() == last)
    }

    @Test func theDraftChangedLastComesFirst() async throws {
        let content = try JSONDecoder().decode(TaskDraftContent.self, from: Data(#"{"title":"Old"}"#.utf8))
        let old = Date(timeIntervalSince1970: 1_700_000_000)
        let records = [1, 3, 2].map { day in
            TrackerRecord.taskDraft(TaskDraft(
                id: UUID(), content: content, createdAt: old, updatedAt: old.addingTimeInterval(day * 86_400)))
        }
        let commands = makeCommandLayer(store: InMemoryTrackerStore(records: records))
        let listed = try await commands.execute(ListDrafts(), as: .user)
        #expect(listed.map(\.updatedAt) == [3, 2, 1].map { old.addingTimeInterval($0 * 86_400) })
        _ = try await commands.execute(SaveDraft(NewTask(title: "New"), draft: listed[2].id), as: .user)
        #expect(try await commands.execute(ListDrafts(), as: .user).first?.id == listed[2].id)
    }

    @Test func aDraftWithoutATitleIsKeptButNotAnEmptyOne() async throws {
        #expect(try await save(NewTask(title: " ", fields: TaskFields(priority: .high, labels: []))) == nil)
        #expect(try await drafts().isEmpty)

        let draft = try #require(try await save(NewTask(title: "", fields: TaskFields(description: "Call them"))))
        #expect(await commandError { try await create(draft.id) }?.field == "title")
        #expect(try await drafts() == [draft])

        // Emptying it removes it.
        #expect(try await save(NewTask(title: ""), over: draft.id) == nil)
        #expect(try await drafts().isEmpty)
    }

    @Test func savingADraftThatWasDeletedMeanwhileKeepsTheText() async throws {
        let draft = try #require(try await save(NewTask(title: "One")))
        try await commands.execute(DeleteDraft(draft: draft.id), as: .user)
        try await save(NewTask(title: "One, longer"), over: draft.id)
        #expect(try await drafts().map(\.task.title) == ["One, longer"])
        #expect(await commandError { try await commands.execute(DeleteDraft(draft: draft.id), as: .user) } != nil)
    }

    // MARK: A draft is not a Task

    @Test func draftsAreInNoViewSearchCountOrTask() async throws {
        let draft = try #require(try await save(NewTask(
            title: "Hidden", fields: TaskFields(plannedDate: Day(year: 2020, month: 1, day: 1)))))

        let all = try await commands.execute(ListTasks(ViewQuery(closed: .all)), as: .user)
        #expect(all.groups.flatMap(\.tasks).isEmpty)
        #expect(try await commands.execute(ListTasks(.today()), as: .user).groups.flatMap(\.tasks).isEmpty)
        #expect(try await commands.execute(SearchTasks(text: "Hidden"), as: .user).isEmpty)
        #expect(try await commands.execute(ListPlannedTasks(), as: .user).isEmpty)
        #expect(try await commands.execute(ListTrash(), as: .user).isEmpty)
        #expect(await commandError {
            try await commands.execute(GetTask(task: draft.id.uuidString), as: .user)
        } != nil)
        // It takes no Task key either.
        #expect(try await commands.execute(CreateTask(title: "Real"), as: .user).key.description == "T-1")
    }

    // MARK: Creating the Task

    @Test func theDialogCreatesWhatItShowsAndTheDraftGoes() async throws {
        let draft = try #require(try await save(NewTask(title: "Old", fields: TaskFields(priority: .low))))
        let task = try await create(draft.id, NewTask(title: "New"))
        #expect(task.title == "New")
        #expect(task.priority == nil)
        #expect(try await drafts().isEmpty)
        // Also when the draft was deleted on another device while the dialog was open.
        #expect(try await create(draft.id, NewTask(title: "Again")).title == "Again")
        #expect(await commandError { try await create(draft.id) }?.localizedDescription == "The draft was not found.")
    }

    @Test func oneUndoTakesTheTaskBackAndBringsTheDraftBack() async throws {
        let draft = try #require(try await save(NewTask(title: "Report")))
        _ = try await create(draft.id)
        try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await drafts() == [draft])
        #expect(try await commands.execute(ListTasks(), as: .user).groups.flatMap(\.tasks).isEmpty)
    }

    @Test func anInvalidTaskLeavesTheDraft() async throws {
        let draft = try #require(try await save(NewTask(title: "Report")))
        let wrong = NewTask(title: "Report", fields: TaskFields(projectKey: "NOPE"))
        #expect(await commandError { try await create(draft.id, wrong) } != nil)
        #expect(try await drafts() == [draft])
    }

    @Test func renamingWhatADraftRefersToChangesNothing() async throws {
        let draft = try #require(try await save(try await fullTask()))
        _ = try await commands.execute(ChangeProjectKey(projectKey: "WORK", newKey: "JOB"), as: .user)
        _ = try await commands.execute(EditLabel(label: "Bug", name: "Defect"), as: .user)
        let status = try await commands.execute(ListStatuses(projectKey: "JOB"), as: .user)
            .first { $0.name == "In Progress" }
        _ = try await commands.execute(
            RenameStatus(statusID: try #require(status).id, name: "Doing"), as: .user)

        #expect(try await drafts().first?.task.fields.projectKey == "JOB")
        #expect(try await drafts().first?.dropped == [])
        _ = try await create(draft.id)
        let details = try await commands.execute(GetTask(task: "JOB-1"), as: .user)
        #expect(details.labels.map(\.name) == ["Defect", "Design"])
        #expect(details.status.name == "Doing")
    }

    @Test func whatIsGoneIsLeftOutAndNamed() async throws {
        let full = try await fullTask()
        let draft = try #require(try await save(full))
        _ = try await commands.execute(DeleteProject(projectKey: "WORK"), as: .user)
        try await commands.execute(DeleteNote(note: try #require(full.note)), as: .user)

        let shown = try #require(try await drafts().first)
        #expect(shown.dropped == ["projectKey", "labels", "note", "status"])
        #expect(shown.task.fields.projectKey == nil)

        let task = try await create(draft.id)
        #expect(task.key.description == "T-1")
        #expect(task.priority == .high)
        #expect(try await commands.labels(of: "T-1") == ["Bug"])
        #expect(try await commands.execute(GetTask(task: "T-1"), as: .user).status.name == "Backlog")
    }

    @Test func aProjectThatComesBackIsInTheDraftAgain() async throws {
        let project = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        try await save(NewTask(title: "Report", fields: TaskFields(projectKey: "WORK")))
        _ = try await commands.execute(DeleteProject(projectKey: "WORK"), as: .user)
        #expect(try await drafts().first?.dropped == ["projectKey"])
        _ = try await commands.execute(RestoreFromTrash(item: project.id), as: .user)
        #expect(try await drafts().first?.dropped == [])
        #expect(try await drafts().first?.task.fields.projectKey == "WORK")
    }

    /// The inline field of a group adds its labels with `addLabels`.
    @Test func aNameThatDoesNotExistIsNamedAndTheRestIsKept() async throws {
        try await commands.label("Bug")
        let draft = try #require(try await save(
            NewTask(title: "Crash", fields: TaskFields(addLabels: ["Bug", "Bgu"]))))
        #expect(draft.dropped == ["labels"])
        _ = try await create(draft.id)
        #expect(try await commands.labels(of: "T-1") == ["Bug"])
    }

    @Test func subtasksComeWithTheDraftAndLoseOnlyWhatIsGone() async throws {
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        try await commands.label("Old", in: "WORK")
        let draft = try #require(try await save(NewTask(
            title: "Trip", fields: TaskFields(projectKey: "WORK"), subtasks: [
                NewTask(title: "Book", fields: TaskFields(labels: ["Old"]), subtasks: [NewTask(title: "Pay")]),
                NewTask(title: "Pack", fields: TaskFields(projectKey: "WORK"))
            ])))
        #expect(draft.dropped.isEmpty)
        _ = try await commands.execute(ChangeProjectKey(projectKey: "WORK", newKey: "JOB"), as: .user)
        try await commands.execute(DeleteLabel(label: "Old", projectKey: "JOB"), as: .user)
        #expect(try await drafts().first?.dropped == ["subtasks"])

        let trip = try await create(draft.id)
        let all = try await commands.execute(ListTasks(), as: .user).groups.flatMap(\.tasks)
        #expect(Set(all.map(\.title)) == ["Trip", "Book", "Pay", "Pack"])
        #expect(all.allSatisfy { $0.projectID == trip.projectID })
        let book = try #require(all.first { $0.title == "Book" })
        #expect(book.parentID == trip.id)
        #expect(all.first { $0.title == "Pay" }?.parentID == book.id)

        try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await drafts().map(\.id) == [draft.id])
        #expect(try await commands.execute(ListTasks(), as: .user).groups.flatMap(\.tasks).isEmpty)
    }

    @Test func aParentThatIsGoneDoesNotBlockItsSubtask() async throws {
        _ = try await commands.execute(CreateTask(title: "Trip"), as: .user)
        let draft = try #require(try await save(NewTask(title: "Book", fields: TaskFields(parent: "T-1"))))
        #expect(draft.dropped.isEmpty)
        try await commands.execute(DeleteTask(task: "T-1"), as: .user)
        #expect(try await drafts().first?.dropped == ["parent"])
        #expect(try await create(draft.id).parentID == nil)
    }

    // MARK: Undo and the Activity log

    @Test func undoLastChangeBringsADeletedDraftBackButDoesNotTakeASavedOneAway() async throws {
        _ = try await commands.execute(CreateTask(title: "Real"), as: .user)
        let draft = try #require(try await save(NewTask(title: "Report")))
        #expect(try await commands.lastEntry().summary == "Created draft “Report”")
        try await commands.execute(DeleteDraft(draft: draft.id), as: .user)
        #expect(try await commands.lastEntry().summary == "Removed draft “Report”")

        try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await drafts() == [draft])
        try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await drafts() == [draft])
        #expect(try await commands.execute(ListTasks(), as: .user).groups.flatMap(\.tasks).isEmpty)
    }

    @Test func theLogOfACreatedTaskNamesTheTask() async throws {
        let draft = try #require(try await save(NewTask(title: "Report")))
        _ = try await create(draft.id)
        #expect(try await commands.lastEntry().summary == "Created Task T-1 “Report”")
    }

    // MARK: Versions and devices

    @Test func aDraftArrivesOnTheOtherDevice() async throws {
        let mac = Device(), iPhone = Device()
        _ = try await iPhone.board()
        let draft = try await mac.commands.execute(SaveDraft(NewTask(title: "Report")), as: .user)
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
        #expect(try await iPhone.commands.execute(ListDrafts(), as: .user) == [draft])
    }

    /// Fields a later version added, and values it knows and this one does not, survive a save here.
    @Test func aDraftOfALaterVersionLosesNothing() async throws {
        let json = #"{"agent":"Claude","mood":{"level":3},"priority":"cosmic","title":"Later"}"#
        let content = try JSONDecoder().decode(TaskDraftContent.self, from: Data(json.utf8))
        let id = UUID()
        let store = InMemoryTrackerStore(records: [
            .taskDraft(TaskDraft(id: id, content: content, createdAt: .distantPast, updatedAt: .distantPast))
        ])
        let commands = makeCommandLayer(store: store)

        var task = try #require(try await commands.execute(ListDrafts(), as: .user).first).task
        #expect(task == NewTask(title: "Later", fields: TaskFields(agent: "Claude")))
        #expect(try await commands.execute(ListDrafts(), as: .user).first?.dropped == ["mood", "priority"])
        task.title = "Now"
        task.fields.agent = nil
        _ = try await commands.execute(SaveDraft(task, draft: id), as: .user)

        let saved = try await store.load().compactMap { record -> TaskDraft? in
            if case .taskDraft(let draft) = record { draft } else { nil }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(bytes: try encoder.encode(try #require(saved.first).content), encoding: .utf8)
            == #"{"mood":{"level":3},"priority":"cosmic","title":"Now"}"#)

        // A value chosen here replaces the one it could not read.
        task.fields.priority = .low
        _ = try await commands.execute(SaveDraft(task, draft: id), as: .user)
        #expect(try await commands.execute(ListDrafts(), as: .user).first?.task.fields.priority == .low)
    }
}
