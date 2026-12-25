import Foundation
@testable import OrganaiserCore
import Testing

/// Quick entry: what is saved, what stays, and what a dictation leaves. The microphone, the speech service and the
/// LLM are fakes.
@MainActor
struct QuickEntryModelTests {
    let bed: CaptureTestbed
    let recorder = FakeAudioRecorder()
    let store = InMemoryUnfinishedTextStore()
    let actions: TaskActionsModel
    var entry: QuickEntryModel { actions.quickEntry }
    var navigator: AppNavigator { actions.navigator }

    init() {
        let llm = FakeCaptureLLM(replies: [[.createTask(title: "Call Anna")]])
        bed = CaptureTestbed(llm: llm, calendar: InMemoryCalendarStore(
            calendars: [CalendarInfo(id: "home", title: "Home", color: .gray, isWritable: true)],
            defaultCalendarID: "home", timeZone: testTimeZone))
        actions = Self.actions(bed.commands, QuickEntryTools(
            unfinished: store, recorder: recorder, transcriber: bed.transcriber, deviceName: "MacBook"))
        navigator.show(.tracker)
    }

    static func actions(_ commands: CommandLayer, _ tools: QuickEntryTools) -> TaskActionsModel {
        TaskActionsModel(tracker: TrackerModel(commands: commands), quickEntry: tools)
    }

    func notes() async throws -> [Note] { try await bed.commands.execute(ListNotes(), as: .user) }

    func settle() async {
        await entry.settle()
        await actions.settle()
    }

    // MARK: Writing

    @Test func returnSavesTheNoteAndTheUserStays() async throws {
        actions.perform(.quickEntry)
        entry.text = "Garden\nBuy seeds"
        entry.save()
        #expect(!entry.isOpen)
        await settle()
        let note = try #require(try await notes().first)
        #expect(note.title == "Garden" && note.body == "Buy seeds" && note.projectID == nil)
        #expect(navigator.selectedArea == .tracker && navigator.request == nil)
        #expect(actions.notice == "Note saved")
        #expect(await bed.llm.requests.isEmpty)
        actions.perform(.quickEntry)
        #expect(entry.text.isEmpty)
        #expect(store.load().isEmpty)

        actions.closeOverlay()
        #expect(actions.press(.us("z", [.command]), at: 0))
        await settle()
        #expect(try await notes().isEmpty)
    }

    @Test func aTextThatWasLeftIsThereAgainAlsoAfterARestart() async throws {
        actions.perform(.quickEntry)
        entry.text = "Half a thought"
        actions.closeOverlay()
        actions.perform(.quickEntry)
        #expect(entry.text == "Half a thought")
        let restarted = Self.actions(bed.commands, QuickEntryTools(unfinished: store))
        restarted.perform(.quickEntry)
        #expect(restarted.quickEntry.text == "Half a thought")
        #expect(try await notes().isEmpty)
    }

    @Test func nothingWrittenSavesNothing() async throws {
        actions.perform(.quickEntry)
        entry.text = " \n"
        entry.save()
        await settle()
        #expect(!entry.isOpen)
        #expect(try await notes().isEmpty)
        #expect(actions.notice == nil)
    }

    @Test func inNotesOfAProjectTheNewNoteBelongsToIt() async throws {
        let project = try await bed.commands.execute(CreateProject(name: "Home", key: "HOME"), as: .user)
        navigator.show(.notes)
        navigator.noteProject = project.id
        actions.perform(.quickEntry)
        entry.text = "Paint"
        entry.save()
        await settle()
        #expect(try await notes().first?.projectID == project.id)
    }

    @Test func withCommandNotesIsAskedToShowTheNoteAndToFindTasksInIt() async throws {
        actions.perform(.quickEntry)
        entry.text = "Call Anna"
        entry.save(finds: true)
        await settle()
        let note = try #require(try await notes().first)
        #expect(note.title == "Call Anna")
        #expect(navigator.selectedArea == .notes)
        #expect(navigator.takeNoteToFindIn() == note.id)  // The Notes screen looks, and shows that it does.
        #expect(navigator.takeNoteToFindIn() == nil)
    }

    // MARK: In the Calendar

    @Test func inTheCalendarReturnCreatesTheEventThatWasRead() async throws {
        navigator.show(.calendar)
        actions.perform(.quickEntry)
        #expect(entry.eventSummary == nil)
        entry.text = "call tomorrow 15:00 for 30 min"
        #expect(entry.eventSummary?.hasSuffix(", 15:00 – 15:30") == true)
        entry.save()
        await settle()
        let event = try #require(navigator.takeShownEvent())
        let tomorrow = Day(containing: CaptureTestbed.now, in: testTimeZone).adding(days: 1)
        #expect(event.title == "Call" && event.start == tomorrow.date(atMinute: 15 * 60, in: testTimeZone))
        #expect(actions.notice == "Event created")
        #expect(try await notes().isEmpty)

        #expect(actions.eventHistory.last != nil)
        #expect(actions.press(.us("z", [.command]), at: 0))
        await settle()
        #expect(try await bed.calendar.event(event.ref) == nil)
        #expect(actions.eventHistory.last == nil)  // Not to be undone a second time in the Calendar.
    }

    @Test func aTextWithoutATimeIsAnAllDayEventToday() async throws {
        navigator.show(.calendar)
        actions.perform(.newEvent)
        entry.text = "Birthday"
        entry.save()
        await settle()
        let event = try #require(navigator.takeShownEvent())
        #expect(event.isAllDay && event.title == "Birthday")
        #expect(Day(containing: event.start, in: testTimeZone) == Day(containing: CaptureTestbed.now, in: testTimeZone))
    }

    @Test func anEventThatCannotBeCreatedLeavesTheTextInThePanel() async throws {
        await bed.calendar.failNextCall(with: CommandError.calendarFailed("Full"))
        navigator.show(.calendar)
        actions.perform(.quickEntry)
        entry.text = "Call"
        entry.save()
        await settle()
        #expect(entry.isOpen)
        #expect(entry.text == "Call")
        #expect(entry.problem != nil)
        entry.text = "Call Anna"
        #expect(entry.problem == nil)
    }
}
