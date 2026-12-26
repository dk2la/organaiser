import Foundation

/// The Events that the command palette finds by their title while the user types: the next ones first, then the past
/// ones from the latest. A recurring Event is found once.
struct EventSearch: Sendable {
    private let events: [(event: Event, title: FoldedText)]

    /// - Parameter events: earliest first.
    init(_ events: [Event], now: Date) {
        let upcoming = events.filter { $0.end > now }
        let past = events.filter { $0.end <= now }.reversed()
        self.events = (upcoming + past).map { ($0, FoldedText($0.title)) }
    }

    func find(_ text: String, limit: Int) -> [Event] {
        let readings = TypedText.words(of: text)
        var found: [Event] = []
        for (event, title) in events where found.count < limit {
            guard readings.contains(where: { $0.allSatisfy(title.contains) }),
                  !found.contains(where: { $0.ref.eventID == event.ref.eventID }) else { continue }
            found.append(event)
        }
        return found
    }
}

/// Reads the Events that can be found. Asking the calendars takes longer than typing a letter, so the palette does it
/// once and not for every letter. Without access to the calendars there are none. It is not in the catalog: Agents use
/// `ListEvents`.
struct ReadEventSearch: Query {
    static let name = "read_event_search"

    /// How far it looks, in days.
    private static let (daysBack, daysAhead) = (90.0, 365.0)

    func execute(in context: inout CommandContext) async throws(CommandError) -> EventSearch {
        guard await context.calendar.authorization() == .granted else { return EventSearch([], now: context.now) }
        let (now, day) = (context.now, 24.0 * 3600)
        let events = try await ListEvents(
            start: now.addingTimeInterval(-Self.daysBack * day), end: now.addingTimeInterval(Self.daysAhead * day)
        ).execute(in: &context)
        return EventSearch(events, now: now)
    }
}
