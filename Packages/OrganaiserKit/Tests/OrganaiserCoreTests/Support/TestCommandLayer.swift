import Foundation
import OrganaiserCore

/// A command layer over in-memory storage and a fixed clock, as every command-layer test uses.
func makeCommandLayer(
    store: InMemoryTrackerStore = InMemoryTrackerStore(),
    now: Date = Date(timeIntervalSince1970: 1_800_000_000)
) -> CommandLayer {
    CommandLayer(store: store, clock: FixedWallClock(now: now))
}
