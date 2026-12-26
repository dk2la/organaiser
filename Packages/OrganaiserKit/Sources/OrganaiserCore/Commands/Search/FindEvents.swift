import Foundation

/// Finds Events by their title while the user types, for the command palette: the next ones first, then the past ones
/// from the latest. A recurring Event is found once. Without access to the calendars there are none. It is not in the
/// catalog: Agents use `ListEvents`.
struct FindEvents: Query {
    static let name = "find_events"

    /// How far it looks, in days.
    private static let (daysBack, daysAhead) = (90.0, 365.0)

    var text: String
    var limit: Int

    func execute(in context: inout CommandContext) async throws(CommandError) -> [Event] {
        let readings = TypedText.words(of: text)
        guard !readings.isEmpty, await context.calendar.authorization() == .granted else { return [] }
        let (now, day) = (context.now, 24.0 * 3600)
        let events = try await ListEvents(
            start: now.addingTimeInterval(-Self.daysBack * day), end: now.addingTimeInterval(Self.daysAhead * day)
        ).execute(in: &context).filter { event in
            let title = FoldedText(event.title)
            return readings.contains { $0.allSatisfy(title.contains) }
        }
        var seen: Set<String> = []
        let upcoming = events.filter { $0.end > now }
        let past = events.filter { $0.end <= now }.reversed()
        return Array((upcoming + past).filter { seen.insert($0.ref.eventID).inserted }.prefix(limit))
    }
}
