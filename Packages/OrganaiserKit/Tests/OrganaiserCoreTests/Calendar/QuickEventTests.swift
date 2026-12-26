import Foundation
@testable import OrganaiserCore
import Testing

@MainActor
struct QuickEventTests {
    let bed = CalendarTestbed(events: [])

    private func read(_ text: String) -> QuickEvent {
        QuickEvent(
            text, now: bed.clock.now, timeZone: bed.commands.timeZone, locale: bed.commands.locale)
    }

    @Test func itSaysWhatItUnderstood() {
        #expect(read("созвон завтра в 15:00 на час").command.title == "Созвон")
        #expect(read("созвон завтра в 15:00 на час").summary == "Thu, Dec 17, 15:00 – 16:00")
        #expect(read("call").summary == "Wed, Dec 16, all day")
        #expect(read("vacation tomorrow for 3 days").summary == "Thu, Dec 17 – Sat, Dec 19")
        #expect(read("tomorrow 15:00").command.title == "New event")
    }

    @Test func itIsCreatedInTheDefaultCalendarAndTheCalendarOpensIt() async throws {
        let event = try await bed.commands.execute(read("call Friday 15:00 for 30 min").command, as: .user)
        #expect(event.title == "Call")
        #expect(event.calendarID == "work")
        #expect(event.start == day(4, hour: 15))
        #expect(event.end == day(4, hour: 15).addingTimeInterval(1800))
        await bed.model.show(event)
        #expect(bed.model.panel?.event == event)
    }
}
