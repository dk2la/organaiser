import Foundation

/// Making a new Event in the grid: its block is drawn or started, gets a title and becomes an Event.
extension CalendarModel {
    /// The block follows the pointer over a day, between two heights given in minutes after midnight.
    public func drag(on day: CalendarDay, from first: Double, to last: Double) {
        guard canCreateEvents, !isCreating else { return }
        if newEvent == nil { close() }
        startBlock(on: day, NewEvent.minutes(from: first, to: last), isDragged: true)
    }

    /// The pointer let go: what is shorter than half an hour was no choice of a length and takes an hour.
    public func endDrag(on day: CalendarDay, from first: Double, to last: Double) {
        guard newEvent?.isDragged == true else { return }
        let minutes = NewEvent.minutes(from: first, to: last)
        startBlock(on: day, minutes.count < 30 ? NewEvent.hour(from: minutes.lowerBound) : minutes)
    }

    /// An hour at a height of the day, given in minutes after midnight.
    public func startNewEvent(on day: CalendarDay, at minute: Double) {
        guard canCreateEvents, !isCreating else { return }
        close()
        startBlock(on: day, NewEvent.hour(from: NewEvent.minutes(from: minute, to: minute).lowerBound))
    }

    /// An hour on the day of `date`: from the next full hour today, from 9:00 on another day.
    public func startNewEvent(on date: Date) {
        guard canCreateEvents, !isCreating else { return }
        close()
        selectedDay = Day(containing: date, in: timeZone).start(in: timeZone)
        let start = NewEvent.start(on: date, now: now, in: timeZone)
        newEvent = NewEvent(start: start, end: start.addingTimeInterval(3600), title: newEvent?.title ?? "")
        reveal(start)
    }

    /// A click on a day of the month: starts a new Event there, unless the click leaves something else.
    public func click(on day: CalendarDay) async {
        if let new = newEvent, !new.title.trimmed.isEmpty {
            await leaveNewEvent()
        } else if panel != nil {
            close()
        } else {
            startNewEvent(on: day.start)
        }
    }

    /// The same today, or on the first shown day while today is out of sight.
    public func startNewEvent() async {
        if calendars.isEmpty { await refresh() }
        if missingAccess == nil, calendarForNewEvents == nil { notify("There is no calendar you can add Events to.") }
        startNewEvent(on: shownInterval.contains(now) ? now : anchor)
    }

    private func startBlock(on day: CalendarDay, _ minutes: Range<Int>, isDragged: Bool = false) {
        let date = Day(containing: day.start, in: timeZone)
        let end = minutes.upperBound == 24 * 60
            ? day.interval.end : date.date(atMinute: minutes.upperBound, in: timeZone)
        newEvent = NewEvent(
            start: date.date(atMinute: minutes.lowerBound, in: timeZone), end: end, title: newEvent?.title ?? "",
            isDragged: isDragged)
    }

    /// Return: creates the Event in the default calendar and shows its panel. The block stays until it is there.
    public func createNewEvent() async {
        guard let new = newEvent, !new.isDragged, !isCreating else { return }
        isCreating = true
        let title = new.title.trimmed
        let created = await changes.create(CreateEvent(
            calendarID: nil, title: title.isEmpty ? Event.untitled : title, start: new.start, end: new.end))
        if created != nil { await refresh() }
        isCreating = false
        guard let created else { return }
        newEvent = nil
        if let shown = events.first(where: { $0.ref == created.ref }) { open(shown) }
    }

    /// Escape: creates nothing.
    public func cancelNewEvent() { newEvent = nil }

    /// What is typed in the new Event's block.
    public var newEventTitle: String {
        get { newEvent?.title ?? "" }
        set { newEvent?.title = newValue }
    }

    /// The field of the title was left some other way. A title that is typed is not lost.
    public func leaveNewEvent() async {
        guard let new = newEvent else { return }
        if new.title.trimmed.isEmpty { cancelNewEvent() } else { await createNewEvent() }
    }
}
