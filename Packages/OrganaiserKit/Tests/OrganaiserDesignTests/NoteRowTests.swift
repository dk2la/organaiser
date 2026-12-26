import Foundation
@testable import OrganaiserCore
import OrganaiserDesign
import Testing

/// The rows of the list of Notes and those under an open Note, as in the redesign prototype.
struct NoteRowTests {
    private static let now = moment("2026-12-24T16:30:00Z")
    private let days = RelativeDays(now: now, timeZone: .gmt, locale: Locale(identifier: "en_GB"))

    private static func moment(_ text: String) -> Date {
        (try? Date(text, strategy: .iso8601)) ?? .distantPast
    }

    // MARK: The list

    private func row(_ title: String, body: String = "", project: String? = nil, changed: String) -> NoteRowContent {
        let note = Note(id: UUID(), title: title, body: body, createdAt: Self.moment(changed))
        return NoteRowContent(note, projectKey: project, now: Self.now, days: days)
    }

    @Test func aRowHasTheTitleTheProjectAndTheStartOfTheText() {
        let row = row(
            "Kitchen measurements", body: "Worktop 240 × 62 cm,\n- window sill at 91 cm.", project: "HOME",
            changed: "2026-12-22T09:00:00Z")
        #expect(row.title == "Kitchen measurements")
        #expect(row.details == "HOME · Worktop 240 × 62 cm, window sill at 91 cm.")
        #expect(row.time == "22 Dec")
    }

    @Test func anEmptyNoteSaysSo() {
        let row = row("", changed: "2026-12-24T16:29:30Z")
        #expect(row.title == "New note")
        #expect(row.details == "No text yet")
    }

    @Test(arguments: [
        ("2026-12-24T16:29:30Z", "Now"), ("2026-12-24T16:04:00Z", "16:04"), ("2026-12-23T23:59:00Z", "Yesterday")
    ])
    func theTimeIsAsShortAsPossible(changed: String, shown: String) {
        #expect(row("Note", changed: changed).time == shown)
    }

    // MARK: Under a Note

    private func finding(
        _ command: ProposedCommand, item: CreatedItem? = nil, in project: String? = "ORG"
    ) -> NoteFindingContent {
        NoteFindingContent(
            NoteFindingsModel.Row(id: UUID(), type: command.type, title: "Call", command: command, item: item),
            noteProjectKey: project, days: days)
    }

    private func event(_ start: String, _ end: String, isAllDay: Bool = false) -> ProposedCommand {
        .createEvent(CreateEvent(
            calendarID: nil, title: "Call", start: Self.moment(start), end: Self.moment(end), isAllDay: isAllDay))
    }

    @Test func anEventSaysWhenItIs() {
        let row = finding(event("2026-12-25T15:00:00Z", "2026-12-25T16:00:00Z"))
        #expect(row.detail == "Tomorrow 15:00")
        #expect(row.systemImage == "calendar")
        let allDay = finding(event("2026-12-24T00:00:00Z", "2026-12-25T00:00:00Z", isAllDay: true))
        #expect(allDay.detail == "Today")
        let days = finding(event("2026-12-25T00:00:00Z", "2026-12-28T00:00:00Z", isAllDay: true))
        #expect(days.detail == "Tomorrow – 27 Dec")
    }

    @Test func aTaskSaysItsDaysAndAnotherProjectThanThatOfTheNote() {
        let tomorrow = days.today.adding(days: 1)
        #expect(finding(.createTask(CreateTask(title: "Call", projectKey: "ORG"))).detail == "Task")
        #expect(
            finding(.createTask(CreateTask(title: "Call", projectKey: "ORG", plannedDate: tomorrow))).detail
                == "Task · Tomorrow")
        #expect(
            finding(.createTask(CreateTask(title: "Call", projectKey: "HOME", deadline: tomorrow))).detail
                == "Task · HOME · due Tomorrow")
        #expect(finding(.createTask(CreateTask(title: "Call")), in: nil).detail == "Task")
    }

    /// A Capture from before dictated Notes can have proposed them.
    @Test func aNoteAndAProjectSayWhatTheyAre() {
        #expect(finding(.createNote(CreateNote(title: "Call", projectKey: "ORG"))).detail == "Note")
        #expect(finding(.createNote(CreateNote(title: "Call", projectKey: "HOME"))).detail == "Note · HOME")
        #expect(finding(.createProject(CreateProject(name: "Call", key: "CALL"))).detail == "New Project · CALL")
        let one = CreateProject(name: "Call", key: "CALL", starterTasks: ["Dial"])
        #expect(finding(.createProject(one)).detail == "New Project · CALL · 1 Task")
        let two = CreateProject(name: "Call", key: "CALL", starterTasks: ["Dial", "Talk"])
        #expect(finding(.createProject(two)).detail == "New Project · CALL · 2 Tasks")
    }

    @Test func whatIsAddedSaysOnlyThat() {
        let item = CreatedItem.task(id: UUID(), key: TaskKey(prefix: "ORG", number: 4))
        let row = finding(.createTask(CreateTask(title: "Call")), item: item)
        #expect(row.detail == "Added")
        #expect(row.isAdded)
    }
}
