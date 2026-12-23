import Foundation
import OrganaiserCore
import Testing

/// Writing a Task in the dialog and creating it.
@MainActor
struct NewTaskModelTests {
    private let bed = NewTaskTestbed()

    @Test func aTitleIsEnough() async throws {
        let model = await bed.open()
        #expect(model.values?.status.name == "Backlog")
        #expect(!model.canCreate)
        model.title = "  "
        #expect(!model.canCreate)
        await model.create()
        #expect(!model.isClosed)

        model.title = "Buy milk\n"
        #expect(model.canCreate)
        await model.create()
        #expect(model.isClosed)
        #expect(try await bed.tasks() == ["Buy milk"])
        #expect(bed.store.load() == nil)
    }

    @Test func everythingIsSetWithTheKeyboard() async throws {
        _ = try await bed.project("Work", "WORK")
        try await bed.commands.label("Bug", .red)
        try await bed.commands.label("Idea")
        _ = try await bed.commands.execute(CreateNote(title: "Hi"), as: .agent(name: "Claude"))
        let model = await bed.open()
        #expect(model.properties == [.status, .priority, .labels, .plannedDate, .deadline, .agent])

        model.title = "Report"
        model.description = "For the *board*"
        try await model.set(.project, typing: "wor")
        try await model.set(.status, typing: "prog")
        try await model.set(.priority, typing: "u")
        try await model.set(.labels, typing: "bug")
        try await model.set(.labels, typing: "idea")
        #expect(model.openMenu == .labels)
        try await model.set(.plannedDate, typing: "завтра")
        try await model.set(.deadline, typing: "in 3 days")
        try await model.set(.agent, typing: "cl")
        #expect(model.openMenu == nil)
        await model.create()

        let details = try await bed.details("WORK-1")
        #expect(details.task.title == "Report")
        #expect(details.task.description == "For the *board*")
        #expect(details.status.name == "In Progress")
        #expect(details.task.priority == .urgent)
        #expect(details.labels.map(\.name) == ["Bug", "Idea"])
        #expect(details.task.plannedDate == bed.friday.adding(days: 1))
        #expect(details.task.deadline == bed.friday.adding(days: 3))
        #expect(details.task.agent == "Claude")
    }

    @Test func whatNobodyUsesIsNotShown() async throws {
        let model = await bed.open()
        #expect(model.properties == [.status, .priority, .labels, .plannedDate, .deadline])
        #expect(!model.press(PressedKey(keyCode: 0, character: "a"), isEditingText: false))
    }

    @Test func aChosenValueCanBeRemoved() async throws {
        try await bed.commands.label("Bug")
        let model = await bed.open(.new(TaskFields(priority: .high, deadline: bed.friday, addLabels: ["Bug"])))
        #expect(model.values?.labels.map(\.name) == ["Bug"])

        try await model.set(.priority, typing: "no")
        try await model.set(.deadline, typing: "remove")
        try await model.set(.labels, typing: "bug")
        let values = try #require(model.values)
        #expect(!EditableProperty.priority.isSet(in: values))
        #expect(!EditableProperty.deadline.isSet(in: values))
        #expect(!EditableProperty.labels.isSet(in: values))
    }

    @Test func anotherProjectBringsItsOwnStatusesAndLabels() async throws {
        let work = try await bed.project("Work", "WORK")
        _ = try await bed.project("Home", "HOME")
        try await bed.commands.label("Idea")
        try await bed.commands.label("Bug", in: "WORK")
        let model = await bed.open(.new(TaskFields(
            projectKey: "WORK", category: .started, labels: ["Idea", "Bug"])))
        #expect(model.values?.project == work)
        #expect(model.leftOut.isEmpty)

        try await model.set(.project, typing: "home")
        #expect(model.values?.status == (try await bed.commands.status("In Progress", in: "HOME")))
        #expect(model.values?.labels.map(\.name) == ["Idea"])
        #expect(model.leftOut == ["Labels"])
        model.title = "Paint"
        await model.create()
        #expect(try await bed.details("HOME-1").status.name == "In Progress")
    }

    @Test func createRightAfterChoosingAProjectWaitsForIt() async throws {
        _ = try await bed.project("Work", "WORK")
        let home = try await bed.project("Home", "HOME")
        let model = await bed.open(.new(TaskFields(projectKey: "WORK", category: .started)))
        model.title = "Paint"
        model.openMenu = .project

        async let choosing: Void = model.choose(.project(home))
        async let creating: Void = model.create()
        _ = await (choosing, creating)
        #expect(try await bed.details("HOME-1").status.name == "In Progress")
    }

    @Test func pressingTwiceCreatesOnce() async throws {
        let model = await bed.open()
        model.title = "Buy milk"
        async let first: Void = model.create()
        async let second: Void = model.create()
        _ = await (first, second)
        await model.create()
        #expect(try await bed.tasks() == ["Buy milk"])
    }

    @Test func createMoreKeepsTheProjectAndTheLabels() async throws {
        let work = try await bed.project("Work", "WORK")
        try await bed.commands.label("Bug")
        let model = await bed.open(.new(TaskFields(projectKey: "WORK", category: .started, labels: ["Bug"])))
        model.createsMore = true
        model.title = "One"
        model.description = "Text"
        model.addSubtask()
        try await model.set(.priority, typing: "high")
        await model.create()

        #expect(!model.isClosed)
        #expect(model.createdTask?.key.description == "WORK-1")
        #expect((model.title, model.description) == ("", ""))
        #expect(model.subtasks.isEmpty)
        let values = try #require(model.values)
        #expect(values.project == work)
        #expect(values.labels.map(\.name) == ["Bug"])
        #expect(values.priority == nil)
        #expect(values.status.name == "Backlog")

        model.title = "Two"
        await model.create()
        #expect(try await bed.tasks() == ["One", "Two"])
        #expect(bed.store.load() == nil)
    }

    @Test func anErrorKeepsTheTextAndLeavesWithTheNextChange() async throws {
        let tracker = InMemoryTrackerStore()
        let bed = NewTaskTestbed(tracker: tracker)
        try await bed.commands.label("Bug")
        let model = await bed.open(.new(TaskFields(labels: ["Bug"])))
        model.title = "Buy milk"
        // The dialog has not heard yet that the label is gone.
        _ = try await bed.commands.execute(DeleteLabel(label: "Bug"), as: .agent(name: "Claude"))
        await model.create()

        #expect(model.errorMessage?.contains("label") == true)
        #expect(model.errorMessage?.contains("tasks[0]") == false)
        #expect(!model.isClosed)
        #expect(model.title == "Buy milk")
        #expect(bed.store.load()?.task.title == "Buy milk")
        model.title = "Buy milk!"
        #expect(model.errorMessage == nil)
    }

    @Test func aChangeElsewhereReachesTheOpenDialog() async throws {
        _ = try await bed.project("Work", "WORK")
        let model = await bed.open(.new(TaskFields(projectKey: "WORK", priority: .high)))
        let following = _Concurrency.Task { await model.follow() }
        defer { following.cancel() }
        model.title = "Report"
        _ = try await bed.commands.execute(DeleteProject(projectKey: "WORK"), as: .agent(name: "Claude"))
        for _ in 0..<2000 where model.leftOut.isEmpty { try await _Concurrency.Task.sleep(for: .milliseconds(1)) }

        #expect(model.leftOut == ["Project"])
        #expect(model.values?.project == nil)
        #expect(model.values?.priority == .high)
        #expect(model.title == "Report")
    }

    @Test func aNewSubtaskShowsWhatItTakesFromItsParent() async throws {
        let work = try await bed.project("Work", "WORK")
        _ = try await bed.commands.execute(
            CreateTask(title: "Trip", projectKey: "WORK", priority: .high), as: .user)
        let model = await bed.open(.new(TaskFields(parent: "WORK-1")))
        #expect(model.form?.parent?.title == "Trip")
        #expect(model.values?.project == work)

        // It cannot be without them: the dialog says so instead of creating something else than it shows.
        try await model.set(.priority, typing: "no")
        #expect(model.values?.priority == .high)
        model.title = "Pack"
        await model.create()
        #expect(try await bed.details("WORK-1").subtasks.map(\.title) == ["Pack"])
    }

    // MARK: Subtasks

    @Test func subtasksAreCreatedWithTheTask() async throws {
        let model = await bed.open()
        model.title = "Trip"
        let first = model.addSubtask()
        #expect(model.addSubtask() == first)
        model.edit(first, title: "Book")
        let second = model.addSubtask(below: first)
        #expect(second != first)
        model.edit(second, title: "Pack")
        model.addSubtask()
        await model.create()
        #expect(try await bed.details("T-1").subtasks.map(\.title) == ["Book", "Pack"])
    }

    @Test func aPastedListBecomesOneSubtaskPerLine() async throws {
        let model = await bed.open()
        let first = model.addSubtask()
        let last = model.edit(first, title: "- Book\n- [ ] Pack\n\n3. Insure\n")
        #expect(model.subtasks.map(\.title) == ["Book", "Pack", "Insure"])
        #expect(model.subtasks.first?.id == first)
        #expect(model.subtasks.last?.id == last)

        #expect(model.removeSubtask(first) == nil)
        #expect(model.removeSubtask(try #require(last)) == model.subtasks.first?.id)
        #expect(model.subtasks.map(\.title) == ["Pack"])
    }

    @Test func returnInASubtaskStartsTheNextOne() async throws {
        let model = await bed.open()
        let first = model.addSubtask()
        let next = model.edit(first, title: "- 5 degrees\n")
        #expect(model.subtasks.map(\.title) == ["- 5 degrees", ""])
        #expect(next == model.subtasks.last?.id)
    }

    // MARK: Keys

    @Test func propertyKeysNeedControlWhileTyping() async throws {
        let model = await bed.open()
        let priority = PressedKey(keyCode: 35, character: "p")
        #expect(!model.press(priority, isEditingText: true))
        #expect(model.press(priority, isEditingText: false))
        #expect(model.openMenu == .priority)

        let deadline = PressedKey(keyCode: 2, character: "d", typed: "D", modifiers: [.control, .shift])
        #expect(model.press(deadline, isEditingText: true))
        #expect(model.openMenu == .deadline)
        #expect(!model.press(deadline, isEditingText: false))
        // The key that types "ы" is S.
        let russian = PressedKey(keyCode: 1, character: "ы", modifiers: [.control], isLatinLayout: false)
        #expect(model.press(russian, isEditingText: true))
        #expect(model.openMenu == .status)
        // With Command it is the same key in both.
        let project = PressedKey(keyCode: 46, character: "m", typed: "M", modifiers: [.shift, .command])
        #expect(model.press(project, isEditingText: true))
        #expect(model.openMenu == .project)
        #expect(!model.press(PressedKey(keyCode: 0, character: "a", modifiers: [.command]), isEditingText: true))

        #expect(NewTaskModel.readableKeys(of: .deadline) == "⇧D")
        #expect(NewTaskModel.readableKeys(of: .deadline, isEditingText: true) == "⌃⇧D")
        #expect(NewTaskModel.readableKeys(of: .project, isEditingText: true) == "⇧⌘M")
    }

    @Test(arguments: [
        PressedKey(keyCode: 0, character: "a", modifiers: [.control]),
        PressedKey(keyCode: 2, character: "d", modifiers: [.control]),
        PressedKey(keyCode: 35, character: "p", modifiers: [.control]),
        PressedKey(keyCode: 2, character: "в", modifiers: [.control], isLatinLayout: false)
    ])
    func controlAndALetterThatEditsTextStaysWithTheText(_ key: PressedKey) async throws {
        let model = await bed.open(.new(TaskFields(agent: "Claude")))
        #expect(!model.press(key, isEditingText: true))
        #expect(model.openMenu == nil)
        var single = key
        single.modifiers = []
        #expect(model.press(single, isEditingText: false))
        for property in [EditableProperty.priority, .agent, .plannedDate] {
            #expect(NewTaskModel.readableKeys(of: property, isEditingText: true) == nil)
        }
    }

    @Test func everyPropertyHasAPlaceInTheDialogAndAKeyThere() async throws {
        _ = try await bed.project("Work", "WORK")
        try await bed.commands.label("Bug")
        try await bed.commands.epic("Launch", in: "WORK")
        _ = try await bed.commands.execute(
            SetProjectSettings(projectKey: "WORK", usesEstimates: true, estimateScale: .linear), as: .user)
        try await bed.commands.weeklySprints(in: "WORK")
        let model = await bed.open(.new(TaskFields(projectKey: "WORK", agent: "Claude")))
        #expect(Set(model.properties + [.project]) == Set(EditableProperty.allCases))
        for property in EditableProperty.allCases {
            #expect(property.action.shortcuts.contains { $0.places.contains(.dialog) })
        }
    }
}
