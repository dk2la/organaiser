import Foundation
import OrganaiserCore
import Testing

/// The Events the open Task was scheduled in, and the Note of the Capture it came from.
@MainActor
struct TaskPageEventsTests {
    private static let holidays = CalendarInfo(
        id: "holidays", title: "Holidays", color: .gray, isWritable: false)

    @Test func schedulingShowsTheEvent() async throws {
        let page = try await TaskPageTestbed(
            title: "Write report", calendar: InMemoryCalendarStore(calendars: [Self.holidays, .work]))
        #expect(page.model.linkedEvents.isEmpty)
        #expect(page.model.writableCalendars == [.work])

        page.model.isScheduling = true
        #expect(await page.model.schedule(calendarID: "work", start: day(0, hour: 10), end: day(0, hour: 11)) == nil)

        #expect(page.model.linkedEvents.map { $0.event?.title } == ["Write report"])
        #expect(try await page.changes() == ["schedule_task"])
    }

    @Test func aFailedScheduleReturnsTheReason() async throws {
        let page = try await TaskPageTestbed(calendar: InMemoryCalendarStore(calendars: [.work]))
        let message = await page.model.schedule(calendarID: "work", start: day(0, hour: 11), end: day(0, hour: 10))
        #expect(message != nil)
        #expect(page.model.linkedEvents.isEmpty)
        // The dialog shows it, not the page behind.
        #expect(page.model.errorMessage == nil)
    }

    @Test func aDeadLinkIsShownAndCanBeRemoved() async throws {
        let page = try await TaskPageTestbed(calendar: InMemoryCalendarStore(calendars: [.work]))
        _ = await page.model.schedule(calendarID: "work", start: day(0, hour: 10), end: day(0, hour: 11))
        let event = try #require(page.model.linkedEvents.first?.event)
        _ = try await page.commands.execute(DeleteEvent(event: event.ref), as: .user)
        await page.model.refreshEvents()
        let link = try #require(page.model.linkedEvents.first)
        #expect(link.event == nil)

        await page.model.removeLink(link.link)
        #expect(page.model.linkedEvents.isEmpty)
    }

    @Test func withoutCalendarAccessTheRestOfThePageStillWorks() async throws {
        let page = try await TaskPageTestbed(calendar: InMemoryCalendarStore(authorization: .denied))
        #expect(page.model.state == .shown)
        #expect(page.model.errorMessage == nil)
        // Said only where it matters: in the dialog for a new Event.
        #expect(page.model.calendarMessage != nil)
        #expect(page.model.writableCalendars.isEmpty)
    }

    @Test func theNoteOfTheCaptureTheTaskCameFromIsShown() async throws {
        let page = try await TaskPageTestbed()
        #expect(page.model.details?.note == nil)
        let key = try await page.stored().key
        let capture = Capture(
            id: UUID(), transcript: "Buy milk tomorrow", createdAt: day(0), status: .processed,
            proposals: [Proposal(
                id: UUID(), command: .createTask(CreateTask(title: "Buy milk")), state: .confirmed,
                createdItem: .task(id: page.id, key: key))])
        await page.store.receiveRemote([.save(.capture(capture))])

        let model = TaskPageModel(commands: makeCommandLayer(store: page.store), taskID: page.id)
        await model.refresh()
        #expect(model.details?.note?.id == capture.id)
        #expect(model.details?.note?.title == "Buy milk tomorrow")
    }
}
