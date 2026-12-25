import OrganaiserCore
import Testing

/// The dialog for a new Task in a window over other apps, opened by the global hotkey.
@MainActor
struct NewTaskWindowModelTests {
    private let bed = NewTaskTestbed()
    private let actions: TaskActionsModel
    private let window: NewTaskWindowModel

    init() {
        actions = TaskActionsModel(
            tracker: TrackerModel(commands: bed.commands), unfinishedTask: bed.store)
        window = NewTaskWindowModel(actions: actions)
    }

    @Test func overAnotherAppNothingIsFilledInFromTheHiddenView() async throws {
        await actions.tracker.refresh()
        #expect(actions.tracker.newTaskFields().plannedDate == bed.friday)
        window.open()
        let dialog = try #require(window.newTask)
        await bed.load(dialog)
        #expect(actions.newTask == nil)
        #expect(dialog.values?.plannedDate == nil)

        dialog.title = "Call the bank"
        await dialog.create()
        #expect(dialog.isClosed)
        #expect(try await bed.tasks() == ["Call the bank"])
    }

    @Test func pressingTheHotkeyAgainKeepsTheDialog() {
        window.open()
        let dialog = window.newTask
        window.open()
        #expect(window.newTask === dialog)
    }

    @Test func inTheMainWindowTheHotkeyOpensTheDialogThere() async throws {
        await actions.tracker.refresh()
        window.open(isMainWindowInFront: true)
        #expect(window.newTask == nil)
        let dialog = try #require(actions.newTask)
        await bed.load(dialog)
        #expect(dialog.values?.plannedDate == bed.friday)
        window.open(isMainWindowInFront: true)
        #expect(actions.newTask === dialog)
    }

    @Test func aDialogLeftOpenInTheMainWindowComesAlong() throws {
        actions.startNewTask()
        let dialog = try #require(actions.newTask)
        dialog.title = "Rep"
        dialog.openMenu = .project
        window.open()
        #expect(window.newTask === dialog)
        #expect(actions.newTask == nil)
        #expect(dialog.title == "Rep")
        #expect(dialog.openMenu == nil)
    }

    /// Two dialogs would overwrite each other's text.
    @Test func thereIsNoSecondDialogInTheMainWindowMeanwhile() throws {
        window.open()
        actions.startNewTask()
        #expect(actions.newTask == nil)
        window.open(isMainWindowInFront: true)
        #expect(actions.newTask == nil)
        window.newTask = nil
        actions.startNewTask()
        #expect(actions.newTask != nil)
    }

    @Test func clickingAwayKeepsTheTextForTheNextDialog() throws {
        window.open()
        window.newTask?.title = "Rep"
        window.newTask?.leave()
        #expect(window.newTask == nil)
        window.open()
        #expect(window.newTask?.title == "Rep")
    }

    @Test func aDraftOpensInTheMainWindow() async throws {
        let draft = try #require(try await bed.commands.execute(
            SaveDraft(NewTask(title: "Report")), as: .user))
        actions.open(draft)
        #expect(actions.newTask?.title == "Report")
        #expect(actions.newTask?.draft == draft.id)
    }
}
