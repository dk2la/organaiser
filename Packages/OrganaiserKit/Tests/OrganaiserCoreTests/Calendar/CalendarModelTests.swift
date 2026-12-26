import Foundation
@testable import OrganaiserCore
import Testing

@MainActor
struct CalendarModelTests {
    let bed = CalendarTestbed()
    var model: CalendarModel { bed.model }

    // MARK: What it shows

    @Test func itShowsTheWeekOfTodayWithItsEvents() async {
        await model.refresh()
        #expect(model.title == "December 2026")
        #expect(bed.titles == ["Review", "Lunch", "Call", "Gym", "Trip"])
        #expect(model.days.map(\.schedule.timed.count) == [1, 2, 0, 1, 0, 0, 0])
        #expect(model.days[4].schedule.allDay.map(\.title) == ["Trip"])
        #expect(model.days.map { model.isToday($0.day) } == [false, false, true, false, false, false, false])
        #expect(model.calendars.map(\.title) == ["Holidays", "Home", "Work"])
    }

    @Test func aWeekOverTheEndOfAMonthIsNamedByTheMonthMostOfItIsIn() async {
        for _ in 0..<2 { await model.showNext() }
        #expect(model.week.start == day(14))
        #expect(model.title == "December 2026")
        await model.showNext()
        #expect(model.title == "January 2027")
    }

    @Test func theMonthShowsTheDayTheUserLookedAt() async {
        await model.showNext()
        await model.showNext()
        await model.showNext()
        await model.show(.month)
        #expect(model.title == "January 2027")
        #expect(model.weeks.count == 5)
        await model.showPrevious()
        #expect(model.title == "December 2026")
        await model.show(.week)
        #expect(model.week.start == day(0))
    }

    @Test func withoutAccessThereIsOnlyTheGrid() async {
        let bed = CalendarTestbed(authorization: .notDetermined)
        await bed.model.refresh()
        #expect(bed.model.missingAccess == .notDetermined)
        #expect(!bed.model.canCreateEvents)
        #expect(bed.model.days.count == 7)
        bed.model.startNewEvent(on: bed.model.days[0].day, at: 600)
        #expect(bed.model.newEvent == nil)
        #expect(await bed.model.requestAccess())
        #expect(bed.model.missingAccess == nil)
        #expect(bed.titles.count == 5)
    }

    @Test func deniedAccessCanOnlyBeGivenInTheSettings() async {
        let bed = CalendarTestbed(authorization: .denied)
        await bed.model.refresh()
        #expect(await !bed.model.requestAccess())
        #expect(bed.model.missingAccess == .denied)
    }

    @Test func aFailureIsShownUntilTheNextTimeItWorks() async {
        await model.refresh()
        await bed.store.failNextCall(with: InMemoryCalendarError.notAuthorized)
        await model.refresh()
        #expect(model.errorMessage != nil)
        #expect(bed.titles.count == 5)
        await model.refresh()
        #expect(model.errorMessage == nil)
    }

    @Test func anEventThatIsGoneTakesItsPanelWithIt() async throws {
        _ = try await bed.open("Lunch")
        try await bed.store.delete(bed.event("Lunch").ref, span: .thisOccurrence)
        await model.refresh()
        #expect(model.panel == nil)
        #expect(model.highlighted == nil)
    }

    // MARK: Showing one that was found

    @Test func anEventThatWasFoundShowsInItsWeekWithItsPanel() async throws {
        let far = Event.sample("Party", calendar: .home, start: day(20, hour: 20))
        await bed.store.add(far)
        await model.show(far)
        #expect(model.week.interval.contains(far.start))
        #expect(bed.highlighted == "Party")
        #expect(model.panel?.title == "Party")
        #expect(model.selectedDay == day(20))
    }

    @Test func anEventThatWasDeletedMeanwhileSaysSo() async {
        await model.show(.sample("Party", calendar: .home, start: day(20, hour: 20)))
        #expect(model.panel == nil)
        #expect(bed.notices == ["The Event is no longer here."])
    }

    // MARK: Making an Event

    @Test(arguments: [
        (600.0, 700.0, 600..<705), (607, 672, 600..<675), (608, 672, 615..<675), (700, 600, 600..<720),
        (600, 602, 600..<615), (-20, 30, 0..<30), (1400, 1500, 1395..<1440), (1440, 1440, 1425..<1440)
    ])
    func aBlockFollowsThePointerInStepsOf15Minutes(first: Double, last: Double, minutes: Range<Int>) {
        #expect(NewEvent.minutes(from: first, to: last) == minutes)
    }

    @Test func draggingDrawsABlockAndReturnCreatesTheEvent() async throws {
        await model.refresh()
        let wednesday = model.days[2].day
        model.drag(on: wednesday, from: 840, to: 850)
        #expect(model.newEvent?.end == day(2, hour: 14).addingTimeInterval(15 * 60))
        model.drag(on: wednesday, from: 840, to: 932)
        #expect(model.newEvent?.isDragged == true)
        #expect(model.days[2].schedule.timed.map(\.id) == [NewEvent.ref])
        await model.createNewEvent()
        #expect(bed.titles.count == 5)  // Not while the pointer is down.
        model.endDrag(on: wednesday, from: 840, to: 932)
        #expect(model.newEvent?.isDragged == false)
        model.newEvent?.title = " Dentist "
        await model.createNewEvent()

        let created = try bed.event("Dentist")
        #expect(created.start == day(2, hour: 14))
        #expect(created.end == day(2, hour: 15).addingTimeInterval(30 * 60))
        #expect(created.calendarID == "work")
        #expect(model.newEvent == nil)
        #expect(model.panel?.event == created)
    }

    @Test func aShortDragTakesAnHour() async {
        await model.refresh()
        let tuesday = model.days[1].day
        model.drag(on: tuesday, from: 600, to: 618)
        model.endDrag(on: tuesday, from: 600, to: 618)
        #expect(model.newEvent?.start == day(1, hour: 10))
        #expect(model.newEvent?.end == day(1, hour: 11))
    }

    @Test func aDoubleClickTakesAnHour() async {
        await model.refresh()
        model.startNewEvent(on: model.days[1].day, at: 612)
        #expect(model.newEvent?.start == day(1, hour: 10).addingTimeInterval(15 * 60))
        #expect(model.newEvent?.end == day(1, hour: 11).addingTimeInterval(15 * 60))
        model.startNewEvent(on: model.days[1].day, at: 1430)
        #expect(model.newEvent?.end == day(2))
    }

    @Test func returnWithoutATitleCreatesANewEventAndEscapeNothing() async throws {
        await model.refresh()
        model.startNewEvent(on: model.days[1].day, at: 600)
        #expect(model.leave())
        #expect(model.newEvent == nil)
        #expect(try await bed.stored().count == 5)
        model.startNewEvent(on: model.days[1].day, at: 600)
        await model.createNewEvent()
        #expect(try bed.event("New event").start == day(1, hour: 10))
    }

    @Test func leavingTheTitleKeepsWhatIsTyped() async throws {
        await model.refresh()
        model.startNewEvent(on: model.days[1].day, at: 600)
        await model.leaveNewEvent()
        #expect(bed.titles.count == 5)
        model.startNewEvent(on: model.days[1].day, at: 600)
        model.newEvent?.title = "Dentist"
        await model.showNext()
        #expect(try await bed.stored().map(\.title).contains("Dentist"))
    }

    @Test func withoutThePointerItStartsAtTheNextFullHour() async {
        await model.startNewEvent()
        #expect(model.newEvent?.start == day(2, hour: 11))
        #expect(model.newEvent?.end == day(2, hour: 12))
        await model.showNext()
        await model.startNewEvent()
        #expect(model.newEvent?.start == day(7, hour: 9))
        model.startNewEvent(on: day(9))
        #expect(model.newEvent?.start == day(9, hour: 9))
    }

    @Test func aClickOnADayOfTheMonthStartsAnEventOrLeavesWhatIsOpen() async throws {
        await model.show(.month)
        let day = model.weeks[2][5].day
        _ = try await bed.open("Lunch")
        await model.click(on: day)
        #expect(model.panel == nil)
        #expect(model.newEvent == nil)
        await model.click(on: day)
        #expect(model.newEvent?.start == day.start.addingTimeInterval(9 * 3600))
        model.newEvent?.title = "Dentist"
        await model.click(on: model.weeks[1][0].day)
        #expect(model.newEvent == nil)
        #expect(try bed.event("Dentist").start == day.start.addingTimeInterval(9 * 3600))
    }

    @Test func aFailureKeepsTheBlockWithItsTitle() async {
        await model.refresh()
        model.startNewEvent(on: model.days[1].day, at: 600)
        model.newEvent?.title = "Dentist"
        await bed.store.failNextCall(with: InMemoryCalendarError.calendarNotFound)
        await model.createNewEvent()
        #expect(model.newEvent?.title == "Dentist")
        #expect(model.errorMessage != nil)
    }

    @Test func onlyReadOnlyCalendarsTakeNoEvents() async {
        let bed = CalendarTestbed(calendars: [CalendarTestbed.holidays], events: [])
        await bed.model.startNewEvent()
        #expect(bed.model.newEvent == nil)
        #expect(bed.notices.count == 1)
    }

    // MARK: Moving

    @Test func anEventThatIsDroppedMoves() async throws {
        await model.refresh()
        model.move(try bed.event("Lunch"), to: day(2, hour: 15))
        await model.settle()
        let lunch = try bed.event("Lunch")
        #expect(lunch.start == day(2, hour: 15))
        #expect(lunch.end == day(2, hour: 16).addingTimeInterval(30 * 60))
    }

    @Test func aRecurringEventAsksOnceWhichOccurrencesMove() async throws {
        let bed = CalendarTestbed(events: [CalendarTestbed.run])
        await bed.model.refresh()
        let tuesday = bed.model.events[1]
        bed.model.move(tuesday, to: day(1, hour: 9))
        #expect(bed.model.changes.question?.title == "Move “Run”?")
        bed.model.changes.cancel()
        await bed.model.settle()
        #expect(bed.model.events[1] == tuesday)
        bed.model.move(tuesday, to: day(1, hour: 9))
        bed.model.changes.answer(.thisOccurrence)
        #expect(bed.model.changes.question == nil)
        await bed.model.settle()
        #expect(bed.model.events.map(\.start) == [
            day(0, hour: 7), day(1, hour: 9), day(2, hour: 7), day(3, hour: 7), day(4, hour: 7), day(5, hour: 7),
            day(6, hour: 7)
        ])
    }
}
