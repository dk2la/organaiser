import Foundation
import OrganaiserCore
import Testing

/// The dialog for a new Task opened from outside the iPhone app: the Home Screen, Control Center, the Action Button
/// or Siri.
@MainActor
struct NewTaskLauncherTests {
    private let bed = NewTaskTestbed()
    private let launcher = Launcher(for: .newTask)
    private let actions: TaskActionsModel

    init() {
        actions = TaskActionsModel(tracker: TrackerModel(commands: bed.commands), unfinishedTask: bed.store)
    }

    /// What the app does when it sees a request.
    private func openFromOutside() {
        launcher.requestStart()
        actions.startNewTask(ifRequestedBy: launcher)
    }

    @Test func onlyTheNewTaskLinkAsksForTheDialog() throws {
        #expect(LaunchLink.newTask.url.absoluteString == "organaiser://new-task")
        #expect(!launcher.open(TaskLink.url(for: UUID())))
        #expect(!launcher.open(LaunchLink.capture.url))
        #expect(!launcher.open(try #require(URL(string: "https://new-task"))))
        #expect(!launcher.hasPendingStart)
        #expect(launcher.open(try #require(URL(string: "ORGANAISER://New-Task"))))
        #expect(launcher.hasPendingStart)
        #expect(TaskLink.taskID(in: LaunchLink.newTask.url) == nil)
        #expect(!LaunchLink.capture.matches(LaunchLink.newTask.url))
    }

    @Test func aRequestMadeBeforeTheAppIsReadyOpensTheDialogOnce() {
        launcher.requestStart()
        actions.startNewTask(ifRequestedBy: launcher)
        #expect(actions.newTask != nil)
        #expect(!launcher.hasPendingStart)
        actions.newTask = nil
        actions.startNewTask(ifRequestedBy: launcher)
        #expect(actions.newTask == nil)
    }

    @Test func nothingIsFilledInFromAViewTheUserDoesNotSee() async throws {
        await actions.tracker.refresh()
        #expect(actions.tracker.newTaskFields().plannedDate == bed.friday)
        openFromOutside()
        let dialog = try #require(actions.newTask)
        await bed.load(dialog)
        #expect(dialog.values?.plannedDate == nil)
    }

    @Test func aDialogThatIsOpenStaysWithItsTextReadyToWrite() throws {
        actions.startNewTask()
        let dialog = try #require(actions.newTask)
        dialog.title = "Rep"
        dialog.openMenu = .project
        openFromOutside()
        #expect(actions.newTask === dialog)
        #expect(dialog.title == "Rep")
        #expect(dialog.openMenu == nil)

        dialog.escape()
        #expect(dialog.isAskingToSaveDraft)
        openFromOutside()
        #expect(actions.newTask === dialog)
        #expect(!dialog.isAskingToSaveDraft)
        #expect(!dialog.isClosed)
    }

    @Test func aDialogThatIsJustClosingIsReplacedAndItsTextComesBack() throws {
        actions.startNewTask()
        let closing = try #require(actions.newTask)
        closing.title = "Rep"
        closing.leave()
        openFromOutside()
        #expect(actions.newTask !== closing)
        #expect(actions.newTask?.isClosed == false)
        #expect(actions.newTask?.title == "Rep")
    }

    @Test func overTheListOfViewsNothingIsFilledIn() async throws {
        await actions.tracker.refresh()
        actions.tracker.showsViewList = true
        actions.startNewTask()
        let dialog = try #require(actions.newTask)
        await bed.load(dialog)
        #expect(dialog.values?.plannedDate == nil)
    }
}
