import Foundation
@testable import OrganaiserCore
import Testing

@MainActor
struct QuickEventTests {
    let bed = CalendarTestbed(events: [])

    @Test func itSaysWhatItUnderstoodWhileTheUserTypes() {
        let quick = QuickEventModel(commands: bed.commands)
        #expect(quick.summary == nil)
        #expect(!quick.canCreate)
        quick.text = "созвон завтра в 15:00 на час"
        #expect(quick.title == "Созвон")
        #expect(quick.summary == "Thu, Dec 17, 15:00 – 16:00")
        quick.text = "call"
        #expect(quick.summary == "Wed, Dec 16, all day")
        quick.text = "vacation tomorrow for 3 days"
        #expect(quick.summary == "Thu, Dec 17 – Sat, Dec 19")
        quick.text = "tomorrow 15:00"
        #expect(quick.title == "New event")
    }

    @Test func itCreatesTheEventInTheDefaultCalendarAndTheCalendarOpensIt() async throws {
        let quick = QuickEventModel(commands: bed.commands)
        quick.text = "call Friday 15:00 for 30 min"
        let event = try #require(await quick.create())
        #expect(event.title == "Call")
        #expect(event.calendarID == "work")
        #expect(event.start == day(4, hour: 15))
        #expect(event.end == day(4, hour: 15).addingTimeInterval(1800))
        #expect(quick.text.isEmpty)
        await bed.model.show(event)
        #expect(bed.model.panel?.event == event)
    }

    @Test func aFailureKeepsTheText() async {
        let bed = CalendarTestbed(authorization: .denied)
        let quick = QuickEventModel(commands: bed.commands)
        quick.text = "call tomorrow"
        #expect(await quick.create() == nil)
        #expect(quick.errorMessage != nil)
        #expect(quick.text == "call tomorrow")
    }
}
