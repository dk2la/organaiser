import Foundation
import Observation

/// The panel of an Event: every value is changed in its place and saved when the user leaves it.
@MainActor
@Observable
public final class EventPanelModel: Identifiable {
    /// Which day the open date menu sets.
    public enum DayField: Hashable, Sendable { case start, end }

    public private(set) var event: Event
    public private(set) var calendars: [CalendarInfo]
    /// The Task the Event was made for.
    public private(set) var linkedTask: Task?

    // What the fields hold until they are saved.
    public var title: String
    public var notes: String
    public var startTime: String
    public var endTime: String
    public var recurrence: RecurrenceDraft

    /// The menu to choose a day in, and what it sets.
    public private(set) var dayMenu: PropertyMenuModel?
    public private(set) var dayField = DayField.start

    /// Makes the changes and asks about those of a recurring Event.
    @ObservationIgnored public let changes: EventChanges
    @ObservationIgnored public let commands: CommandLayer
    /// The times an Event had before it became an all-day one here, in case that was a mistake.
    @ObservationIgnored private var timesOfDay: (start: Int, length: TimeInterval)?

    init(event: Event, calendars: [CalendarInfo], changes: EventChanges, commands: CommandLayer) {
        self.event = event
        self.calendars = calendars
        self.changes = changes
        self.commands = commands
        let fields = Fields(event, in: commands.timeZone)
        title = fields.title
        notes = fields.notes
        startTime = fields.startTime
        endTime = fields.endTime
        recurrence = fields.recurrence
    }

    /// A panel of its own, outside the Calendar, e.g. on the page of a Task.
    /// - Parameters:
    ///   - onChange: runs after each change.
    ///   - close: runs when the Event is deleted.
    public convenience init(
        event: Event, calendars: [CalendarInfo], commands: CommandLayer,
        onChange: @escaping @MainActor () async -> Void, close: @escaping @MainActor () -> Void
    ) {
        let changes = EventChanges(commands: commands)
        self.init(event: event, calendars: calendars, changes: changes, commands: commands)
        changes.onChange = { [weak self] _, after in
            if let after { self?.accept(after) } else { close() }
            await onChange()
        }
        changes.onRefusal = { [weak self] _ in self?.revert() }
    }

    private var timeZone: TimeZone { commands.timeZone }

    // MARK: What it shows

    public var calendar: CalendarInfo? { calendars.first { $0.id == event.calendarID } }

    public var isEditable: Bool { calendar?.isWritable ?? false }

    /// Why nothing can be changed; nil when it can.
    public var readOnlyReason: String? {
        isEditable ? nil : CommandError.calendarReadOnly(calendar?.title ?? "Unknown").localizedDescription
    }

    /// The calendars the Event can move to.
    public var writableCalendars: [CalendarInfo] { calendars.filter(\.isWritable) }

    var startDay: Day { Day(containing: event.start, in: timeZone) }
    /// The last day the Event takes.
    var endDay: Day { Day(containing: max(event.end.addingTimeInterval(-1), event.start), in: timeZone) }

    /// "Tue, Dec 22".
    public var startDayName: String { name(of: startDay) }

    /// The last day of an Event that can take several: an all-day one, or one that takes longer than a day.
    public var endDayName: String? {
        event.isAllDay || event.end.timeIntervalSince(event.start) >= 24 * 3600 ? name(of: endDay) : nil
    }

    private func name(of day: Day) -> String {
        day.name(today: Day(containing: commands.clock.now, in: timeZone), in: commands.locale)
    }

    // MARK: Saving

    /// Whether a field holds something that is not saved.
    public var hasUnsavedText: Bool {
        let saved = Fields(event, in: timeZone)
        return title != saved.title || notes != saved.notes || startTime != saved.startTime || endTime != saved.endTime
    }

    public func saveTitle() {
        let new = title.trimmed
        if new.isEmpty { title = event.title }  // An Event keeps a name.
        guard !new.isEmpty, new != event.title else { return }
        change(EventChanges.Edit(title: new))
    }

    public func saveNotes() {
        let new = notes.trimmed
        guard new != (event.notes ?? "").trimmed else { return }
        change(EventChanges.Edit(notes: new))
    }

    /// Moves the Event, as long as it is, to the time in the field.
    public func saveStartTime() {
        guard startTime != Fields.text(of: event.start, in: timeZone) else { return }
        guard let minute = ClockTime(typed: startTime)?.minutes() else {
            startTime = Fields.text(of: event.start, in: timeZone)
            return
        }
        let start = startDay.date(atMinute: minute, in: timeZone)
        setTimes(start: start, end: start.addingTimeInterval(event.end.timeIntervalSince(event.start)))
    }

    /// The end can also be on another day: "tomorrow 2:00".
    public func saveEndTime() {
        guard endTime != Fields.text(of: event.end, in: timeZone) else { return }
        if let end = typedEnd, end > event.start {
            change(EventChanges.Edit(end: end))
        } else {
            endTime = Fields.text(of: event.end, in: timeZone)
        }
    }

    private var typedEnd: Date? {
        guard let minute = ClockTime(typed: endTime)?.minutes() else {
            let phrase = EventPhrase(endTime, now: event.start, timeZone: timeZone)
            return phrase.title.isEmpty && !phrase.isAllDay ? phrase.times(in: timeZone).start : nil
        }
        let isLong = event.end.timeIntervalSince(event.start) >= 24 * 3600
        let day = isLong ? endDay : startDay
        let end = day.date(atMinute: minute, in: timeZone)
        // "23:00 – 1:00" ends the next day.
        return end > event.start ? end : day.adding(days: 1).date(atMinute: minute, in: timeZone)
    }

    public func setAllDay(_ isAllDay: Bool) {
        guard isAllDay != event.isAllDay else { return }
        if isAllDay {
            timesOfDay = (minute(of: event.start), event.end.timeIntervalSince(event.start))
            change(EventChanges.Edit(
                start: startDay.start(in: timeZone), end: endDay.adding(days: 1).start(in: timeZone), isAllDay: true))
        } else {
            let (minute, length) = timesOfDay ?? (9 * 60, 3600)
            let start = startDay.date(atMinute: minute, in: timeZone)
            change(EventChanges.Edit(start: start, end: start.addingTimeInterval(length), isAllDay: false))
        }
    }

    public func move(toCalendar id: CalendarInfo.ID) {
        if id != event.calendarID { change(EventChanges.Edit(calendarID: id)) }
    }

    public func saveRecurrence() {
        guard isEditable else { return }
        if let change = recurrence.change { changes.change(event, .edit(change)) }
    }

    /// Saves every field, e.g. before the panel closes with one of them still open.
    public func save() {
        saveTitle()
        saveNotes()
        if !event.isAllDay {
            saveStartTime()
            saveEndTime()
        }
        saveRecurrence()
    }

    public func delete() {
        if isEditable { changes.change(event, .delete) }
    }

    private func change(_ edit: EventChanges.Edit) {
        if isEditable { changes.change(event, .edit(edit)) } else { revert() }
    }

    private func setTimes(start: Date, end: Date) {
        change(EventChanges.Edit(start: start, end: end))
    }

    private func minute(of date: Date) -> Int {
        Int(date.timeIntervalSince(Day(containing: date, in: timeZone).start(in: timeZone)) / 60)
    }

    // MARK: The days

    public func openDayMenu(for field: DayField = .start) {
        guard isEditable else { return }
        dayField = field
        dayMenu = .eventDay(
            field == .start ? "Move to Another Date" : "Last Day", commands: commands,
            current: field == .start ? startDay : endDay)
    }

    public func closeDayMenu() { dayMenu = nil }

    /// Sets the day that was chosen in the menu.
    public func choose(_ choice: PropertyChoice) {
        dayMenu = nil
        guard case .day(let day?) = choice else { return }
        if dayField == .start { move(to: day) } else { setEndDay(day) }
    }

    /// Moves the Event to `day`: it starts and ends at the same times there.
    func move(to day: Day) {
        guard day != startDay else { return }
        let start = day.date(atMinute: minute(of: event.start), in: timeZone)
        guard event.isAllDay else {
            return setTimes(start: start, end: start.addingTimeInterval(event.end.timeIntervalSince(event.start)))
        }
        let days = Int((event.end.timeIntervalSince(event.start) / (24 * 3600)).rounded())
        setTimes(start: start, end: day.adding(days: max(days, 1)).start(in: timeZone))
    }

    private func setEndDay(_ day: Day) {
        let end = event.isAllDay
            ? max(day, startDay).adding(days: 1).start(in: timeZone)
            : max(day, startDay).date(atMinute: minute(of: event.end), in: timeZone)
        if end != event.end, end > event.start { change(EventChanges.Edit(end: end)) }
    }

    // MARK: Taking over changes

    /// Shows the Event as it is now. What the user is typing stays.
    func accept(_ event: Event, calendars: [CalendarInfo]? = nil) {
        if let calendars, calendars != self.calendars { self.calendars = calendars }
        guard event != self.event else { return }
        let (old, new) = (Fields(self.event, in: timeZone), Fields(event, in: timeZone))
        self.event = event
        // A field that was saved holds the new value already, but for the space around it.
        if title == old.title || title.trimmed == new.title { title = new.title }
        if notes == old.notes || notes.trimmed == new.notes { notes = new.notes }
        if startTime == old.startTime || !event.isAllDay && ClockTime(typed: startTime) != nil {
            startTime = new.startTime
        }
        if endTime == old.endTime || !event.isAllDay && typedEnd == event.end { endTime = new.endTime }
        recurrence = new.recurrence
    }

    /// Shows what is saved.
    func revert() {
        let fields = Fields(event, in: timeZone)
        title = fields.title
        notes = fields.notes
        startTime = fields.startTime
        endTime = fields.endTime
        recurrence = fields.recurrence
    }

    /// Reads the Task the Event was made for.
    public func loadLinkedTask() async {
        guard let id = event.linkedTaskID else { return linkedTask = nil }
        linkedTask = try? await commands.execute(GetTask(task: id.uuidString), as: .user).task
    }

    /// The values of an Event as the fields show them.
    private struct Fields {
        let title: String
        let notes: String
        let startTime: String
        let endTime: String
        let recurrence: RecurrenceDraft

        init(_ event: Event, in timeZone: TimeZone) {
            title = event.title
            notes = event.notes ?? ""
            startTime = Self.text(of: event.start, in: timeZone)
            endTime = Self.text(of: event.end, in: timeZone)
            recurrence = RecurrenceDraft(of: event, in: timeZone)
        }

        static func text(of date: Date, in timeZone: TimeZone) -> String { date.clockText(in: timeZone) }
    }
}

extension Date {
    /// The time as the hours of the grid are written: "9:00", "15:30".
    public func clockText(in timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: self)
        let minute = parts.minute ?? 0
        return "\(parts.hour ?? 0):\(minute < 10 ? "0" : "")\(minute)"
    }
}
