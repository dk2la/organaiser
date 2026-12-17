import Foundation
import OrganaiserCore

/// A command layer over in-memory storage, a fake calendar and a fixed clock, as every command-layer test uses.
func makeCommandLayer(
    store: InMemoryTrackerStore = InMemoryTrackerStore(),
    calendar: InMemoryCalendarStore = InMemoryCalendarStore(),
    now: Date = Date(timeIntervalSince1970: 1_800_000_000)
) -> CommandLayer {
    CommandLayer(store: store, calendar: calendar, clock: FixedWallClock(now: now))
}
