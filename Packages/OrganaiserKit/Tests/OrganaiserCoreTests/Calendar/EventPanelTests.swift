import Foundation
@testable import OrganaiserCore
import Testing

@MainActor
struct EventPanelTests {
    let bed = CalendarTestbed()
    var model: CalendarModel { bed.model }

    @Test func itShowsWhatTheEventIs() async throws {
        let panel = try await bed.open("Lunch")
        #expect(panel.title == "Lunch")
        #expect(panel.startDayName == "Tue, Dec 15")
        #expect(panel.endDayName == nil)
        #expect(panel.startTime == "13:00")
        #expect(panel.endTime == "14:30")
        #expect(panel.calendar?.title == "Home")
        #expect(panel.recurrence.summary == "Does not repeat")
        #expect(panel.isEditable)
        #expect(panel.writableCalendars.map(\.title) == ["Home", "Work"])
    }

    @Test func aTextIsSavedWhenItsFieldIsLeft() async throws {
        let panel = try await bed.open("Lunch")
        #expect(!panel.hasUnsavedText)
        panel.title = "Lunch with Max "
        #expect(panel.hasUnsavedText)
        panel.saveTitle()
        panel.notes = "At noon"
        panel.saveNotes()
        await model.settle()
        let lunch = try bed.event("Lunch with Max")
        #expect(lunch.notes == "At noon")
        #expect(panel.title == "Lunch with Max")
        #expect(panel.event == lunch)
    }

    @Test func anEmptyTitleGoesBackAndTheSameValueChangesNothing() async throws {
        let panel = try await bed.open("Lunch")
        panel.title = "  "
        panel.save()
        await model.settle()
        #expect(panel.title == "Lunch")
        let log = try await bed.commands.execute(ListActivityLog(), as: .user)
        #expect(log.isEmpty)
    }

    @Test func closingThePanelSavesTheOpenField() async throws {
        let panel = try await bed.open("Lunch")
        panel.title = "Brunch"
        model.open(try bed.event("Gym"))
        await model.settle()
        #expect(bed.titles.contains("Brunch"))
        #expect(model.panel?.title == "Gym")
    }

    // MARK: Times

    @Test(arguments: [
        ("15", 15.0, 16.5), ("9:15", 9.25, 10.75), ("3 pm", 15, 16.5), ("1530", 15.5, 17), ("nonsense", 13, 14.5)
    ])
    func theStartMovesTheEvent(typed: String, start: Double, end: Double) async throws {
        let panel = try await bed.open("Lunch")
        panel.startTime = typed
        panel.saveStartTime()
        await model.settle()
        let lunch = try bed.event("Lunch")
        #expect(lunch.start == day(1).addingTimeInterval(start * 3600))
        #expect(lunch.end == day(1).addingTimeInterval(end * 3600))
        #expect(panel.startTime == lunch.start.clockText(in: testTimeZone))
    }

    @Test(arguments: [("15:00", 15.0), ("1:00", 25), ("Dec 17 12:00", 60), ("abc", 14.5), ("13:00", 37)])
    func theEndChangesTheLength(typed: String, end: Double) async throws {
        let panel = try await bed.open("Lunch")
        panel.endTime = typed
        panel.saveEndTime()
        await model.settle()
        let lunch = try bed.event("Lunch")
        #expect(lunch.start == day(1, hour: 13))
        #expect(lunch.end == day(1).addingTimeInterval(end * 3600))
        #expect(panel.endTime == lunch.end.clockText(in: testTimeZone))
    }

    @Test func allDayAndBackKeepsTheTimes() async throws {
        let panel = try await bed.open("Lunch")
        panel.setAllDay(true)
        await model.settle()
        var lunch = try bed.event("Lunch")
        #expect(lunch.isAllDay)
        #expect(lunch.start == day(1))
        #expect(lunch.end == day(2))
        #expect(panel.endDayName == "Tue, Dec 15")
        panel.setAllDay(false)
        await model.settle()
        lunch = try bed.event("Lunch")
        #expect(!lunch.isAllDay)
        #expect(lunch.start == day(1, hour: 13))
        #expect(lunch.end == day(1, hour: 14).addingTimeInterval(1800))
    }

    @Test func theDaysOfAnAllDayEventAreChosenInTheMenu() async throws {
        let panel = try await bed.open("Trip")
        panel.openDayMenu(for: .end)
        panel.choose(.day(Day(year: 2026, month: 12, day: 20)))
        await model.settle()
        #expect(try bed.event("Trip").end == day(7))
        #expect(panel.endDayName == "Sun, Dec 20")
        panel.openDayMenu()
        #expect(panel.dayMenu?.currentDay == Day(year: 2026, month: 12, day: 18))
        panel.choose(.day(Day(year: 2026, month: 12, day: 21)))
        await model.settle()
        // The panel stays with the Event in the week it moved to.
        let trip = try bed.event("Trip")
        #expect(trip.start == day(7))
        #expect(trip.end == day(10))
        #expect(model.week.start == day(7))
        #expect(model.panel?.event == trip)
    }

    @Test func theDateMenuHasNoEntryToRemoveTheDay() async throws {
        let panel = try await bed.open("Lunch")
        panel.openDayMenu()
        let menu = try #require(panel.dayMenu)
        await menu.settle()
        #expect(!menu.entries.isEmpty)
        #expect(menu.entries.allSatisfy { $0.choice != .day(nil) })
    }

    // MARK: Calendar and deletion

    @Test func itMovesToAnotherCalendar() async throws {
        let panel = try await bed.open("Lunch")
        panel.move(toCalendar: "work")
        await model.settle()
        #expect(try bed.event("Lunch").calendarID == "work")
        #expect(panel.calendar?.title == "Work")
    }

    @Test func deletingClosesThePanel() async throws {
        let panel = try await bed.open("Lunch")
        panel.delete()
        await model.settle()
        #expect(!bed.titles.contains("Lunch"))
        #expect(model.panel == nil)
        #expect(bed.notices == ["Event deleted"])
    }

    @Test func aReadOnlyEventSaysWhyItStays() async throws {
        await bed.store.add(.sample("New Year", calendar: CalendarTestbed.holidays, start: day(2, hour: 12)))
        let panel = try await bed.open("New Year")
        #expect(!panel.isEditable)
        #expect(panel.readOnlyReason?.contains("Holidays") == true)
        panel.title = "Mine"
        panel.saveTitle()
        panel.openDayMenu()
        panel.delete()
        await model.settle()
        #expect(panel.title == "New Year")
        #expect(panel.dayMenu == nil)
        #expect(bed.titles.contains("New Year"))
    }

    // MARK: Recurring Events

    @Test func aChangeOfARecurringEventAsksOnce() async throws {
        let bed = CalendarTestbed(events: [CalendarTestbed.run])
        await bed.model.refresh()
        bed.model.open(bed.model.events[2])
        let panel = try #require(bed.model.panel)
        panel.title = "Long run"
        panel.notes = "In the park"
        panel.save()
        let question = try #require(bed.model.changes.question)
        #expect(question.allowsThisOccurrence)
        #expect(!question.isDeletion)
        bed.model.changes.answer(.futureOccurrences)
        #expect(bed.model.changes.question == nil)
        await bed.model.settle()
        #expect(bed.titles == ["Run", "Run"] + Array(repeating: "Long run", count: 5))
        #expect(bed.model.events[2].notes == "In the park")
        // The rest of the series is another Event now, and the panel goes on with it.
        #expect(bed.model.panel?.event == bed.model.events[2])
        panel.title = "Short run"
        panel.saveTitle()
        bed.model.changes.answer(.thisOccurrence)
        await bed.model.settle()
        #expect(bed.model.events.map(\.title)[1...3] == ["Run", "Short run", "Long run"])
    }

    @Test func cancellingLeavesTheEventAsItWas() async throws {
        let bed = CalendarTestbed(events: [CalendarTestbed.run])
        await bed.model.refresh()
        bed.model.open(bed.model.events[2])
        bed.model.panel?.title = "Long run"
        bed.model.panel?.saveTitle()
        bed.model.changes.cancel()
        #expect(bed.model.panel?.title == "Run")
        await bed.model.settle()
        #expect(Set(bed.titles) == ["Run"])
    }

    @Test func repeatingIsForAllFutureOccurrences() async throws {
        let panel = try await bed.open("Review")
        panel.recurrence.choice = .every(.daily)
        panel.recurrence.interval = 2
        #expect(panel.recurrence.summary == "Every 2 days")
        panel.saveRecurrence()
        await model.settle()
        #expect(bed.titles.count { $0 == "Review" } == 4)
        #expect(model.panel?.event.isRecurring == true)
        model.panel?.recurrence.choice = .never
        model.panel?.saveRecurrence()
        #expect(model.changes.question?.allowsThisOccurrence == false)
        model.changes.answer(.futureOccurrences)
        await model.settle()
        #expect(bed.titles.count { $0 == "Review" } == 1)
        #expect(model.panel?.event.isRecurring == false)
    }

    @Test func theSameRuleIsNoChange() throws {
        var draft = RecurrenceDraft(of: CalendarTestbed.run, in: testTimeZone)
        #expect(draft.change == nil)
        draft.choice = .every(.weekly)
        #expect(draft.change?.recurrence == Recurrence(frequency: .weekly))
        draft.toggle(.monday)
        #expect(draft.weekdays == [.monday])
        draft.toggle(.friday)
        #expect(draft.recurrence?.weekdays == [.monday, .friday])
    }

    @Test func aRuleOfAnotherAppStays() {
        var event = CalendarTestbed.run
        event.recurrence = nil
        var draft = RecurrenceDraft(of: event, in: testTimeZone)
        #expect(draft.canBeCustom)
        #expect(draft.choice == .custom)
        #expect(draft.change == nil)
        draft.choice = .never
        #expect(draft.change?.repeats == false)
    }

    // MARK: Its Task, and a panel of its own

    @Test func itNamesTheTaskItWasMadeFor() async throws {
        let task = try await bed.commands.execute(CreateTask(title: "Write"), as: .user)
        _ = try await bed.commands.execute(
            ScheduleTask(task: task.id.uuidString, calendarID: "home", start: day(2, hour: 15), end: day(2, hour: 16)),
            as: .user)
        let panel = try await bed.open("Write")
        await panel.loadLinkedTask()
        #expect(panel.linkedTask?.id == task.id)
    }

    @Test func aPanelOutsideTheCalendarSavesAndCloses() async throws {
        await model.refresh()
        var changes = 0
        var isClosed = false
        let panel = EventPanelModel(
            event: try bed.event("Lunch"), calendars: model.calendars, commands: bed.commands,
            onChange: { changes += 1 }, close: { isClosed = true })
        panel.title = "Brunch"
        panel.saveTitle()
        await panel.changes.settle()
        #expect(panel.event.title == "Brunch")
        #expect(changes == 1)
        panel.delete()
        await panel.changes.settle()
        #expect(isClosed)
        #expect(try await !bed.stored().map(\.title).contains("Brunch"))
    }
}
