import Foundation
@testable import OrganaiserCore
import Testing

/// Finding Events in the command palette. In the testbed it is Wednesday morning.
@MainActor
struct EventSearchTests {
    private func search(_ bed: CalendarTestbed) async throws -> EventSearch {
        try await bed.commands.execute(ReadEventSearch(), as: .user)
    }

    @Test func theNextOnesComeFirstThenThePastFromTheLatest() async throws {
        let events = [
            Event.sample("Call Ann", calendar: .work, start: day(0, hour: 9)),
            .sample("Call Bob", calendar: .work, start: day(1, hour: 9)),
            .sample("Call Eve", calendar: .work, start: day(4, hour: 9)),
            .sample("Call Dan", calendar: .work, start: day(3, hour: 9)),
            .sample("Lunch", calendar: .home, start: day(3, hour: 13))
        ]
        let search = try await search(CalendarTestbed(events: events))

        #expect(search.find("call", limit: 8).map(\.title) == ["Call Dan", "Call Eve", "Call Bob", "Call Ann"])
        #expect(search.find("call", limit: 2).map(\.title) == ["Call Dan", "Call Eve"])
        #expect(search.find("b CÁLL", limit: 8).map(\.title) == ["Call Bob"])
        #expect(search.find("сфдд", limit: 1).map(\.title) == ["Call Dan"])  // "call" with a Russian keyboard.
        #expect(search.find("dentist", limit: 8).isEmpty)
        #expect(search.find("  ", limit: 8).isEmpty)
    }

    @Test func aRecurringEventIsFoundOnceAsItsNextOccurrence() async throws {
        let search = try await search(CalendarTestbed(events: [CalendarTestbed.run]))

        #expect(search.find("run", limit: 8).map(\.start) == [day(3, hour: 7)])
    }

    @Test func withoutAccessThereAreNone() async throws {
        let search = try await search(CalendarTestbed(authorization: .denied))

        #expect(search.find("lunch", limit: 8).isEmpty)
    }

    @Test func thePaletteFindsWhatIsAddedWhileItIsOpen() async throws {
        let bed = CalendarTestbed()
        let actions = TaskActionsModel(tracker: TrackerModel(commands: bed.commands))
        let palette = actions.palette
        palette.open()
        palette.text = "dentist"
        await palette.settle()
        #expect(palette.found.events.isEmpty)
        let following = _Concurrency.Task { await palette.followUpdates() }
        defer { following.cancel() }

        // It may not have begun to follow yet, so an Event is added until one is seen.
        for number in 1...200 where palette.found.events.isEmpty {
            await bed.store.add(.sample("Dentist \(number)", calendar: .home, start: day(5)))
            try await _Concurrency.Task.sleep(for: .milliseconds(5))
            await palette.settle()
        }
        #expect(!palette.found.events.isEmpty)
    }
}
