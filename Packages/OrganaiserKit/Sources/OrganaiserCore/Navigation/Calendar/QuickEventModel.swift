import Foundation
import Observation

/// Makes an Event of one written line, such as "call tomorrow 15:00": says what it understood while the user types and
/// creates the Event in the default calendar. The panel around it shows `summary` and calls `create()` on Return.
@MainActor
@Observable
public final class QuickEventModel {
    public var text = "" {
        didSet { if text != oldValue { errorMessage = nil } }
    }
    public private(set) var errorMessage: String?
    public private(set) var isCreating = false

    private let commands: CommandLayer

    public init(commands: CommandLayer) {
        self.commands = commands
    }

    /// What the line says; nil while it is empty.
    public var phrase: EventPhrase? {
        text.trimmed.isEmpty ? nil : EventPhrase(text, now: commands.clock.now, timeZone: commands.timeZone)
    }

    public var title: String? { phrase.map { $0.title.isEmpty ? Event.untitled : $0.title } }

    /// When it will be: "Sat, Dec 26, 15:00 – 16:00", or "Fri, Dec 25, all day".
    public var summary: String? {
        guard let phrase else { return nil }
        let today = Day(containing: commands.clock.now, in: commands.timeZone)
        let day = phrase.day.name(today: today, in: commands.locale)
        let times = phrase.times(in: commands.timeZone)
        guard phrase.isAllDay else {
            return "\(day), \(times.start.clockText(in: commands.timeZone)) – "
                + times.end.clockText(in: commands.timeZone)
        }
        let last = Day(containing: times.end.addingTimeInterval(-1), in: commands.timeZone)
        return last == phrase.day ? "\(day), all day" : "\(day) – \(last.name(today: today, in: commands.locale))"
    }

    public var canCreate: Bool { phrase != nil && !isCreating }

    /// Creates the Event; nil when that failed, and `errorMessage` says why. Show it with
    /// `AppNavigator.perform(.showEvent(event))`: that opens its panel in the Calendar.
    public func create() async -> Event? {
        guard canCreate, let phrase, let title else { return nil }
        isCreating = true
        defer { isCreating = false }
        let times = phrase.times(in: commands.timeZone)
        do {
            let event = try await commands.execute(
                CreateEvent(
                    calendarID: nil, title: title, start: times.start, end: times.end, isAllDay: phrase.isAllDay),
                as: .user)
            text = ""
            return event
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}
