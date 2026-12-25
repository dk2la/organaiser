/// What the keys and the command palette do in the Calendar.
@MainActor
public final class CalendarScreenActions: ScreenActions {
    private unowned let model: CalendarModel

    init(model: CalendarModel) {
        self.model = model
    }

    public var area: Area { .calendar }

    public var subjectName: String? { model.highlighted?.shownTitle }

    /// An Event in a read-only calendar can only be opened.
    public var itemActions: [AppAction] {
        guard let event = model.highlighted else { return [] }
        return model.canChange(event) ? [.openTask, .changeEventDate, .deleteEvent] : [.openTask]
    }

    public var screenActions: [AppAction] { [.showToday, .showPrevious, .showNext, .showWeek, .showMonth] }

    public func perform(_ action: AppAction) -> Bool {
        switch action {
        case .openTask, .changeEventDate, .deleteEvent: performOnEvent(action)
        case .highlightPrevious: model.moveHighlight(.up)
        case .highlightNext: model.moveHighlight(.down)
        case .highlightPreviousColumn: model.moveHighlight(.left)
        case .highlightNextColumn: model.moveHighlight(.right)
        case .clearSelection: return model.leave()
        default: return performOnScreen(action)
        }
        return true
    }

    private func performOnScreen(_ action: AppAction) -> Bool {
        let model = model
        switch action {
        case .showToday: model.run { await model.showToday() }
        case .showPrevious: model.run { await model.showPrevious() }
        case .showNext: model.run { await model.showNext() }
        case .showWeek: model.run { await model.show(.week) }
        case .showMonth: model.run { await model.show(.month) }
        case .undo: model.run { await model.undo() }
        default: return false
        }
        return true
    }

    private func performOnEvent(_ action: AppAction) {
        guard let event = model.highlighted else { return }
        guard action == .openTask || model.canChange(event) else { return model.notify(model.readOnlyReason(event)) }
        switch action {
        case .changeEventDate:
            model.open(event)
            model.panel?.openDayMenu()
        case .deleteEvent: model.changes.change(event, .delete)
        default: model.open(event)
        }
    }
}

extension CalendarModel {
    /// Highlights another Event: up and down in the order of time, left and right on another day. An open panel
    /// follows. Without a highlight it begins with the Event that is on now or comes next.
    func moveHighlight(_ direction: TaskSelectionModel.Direction) {
        let days = shownDays
        let order = days.flatMap(\.self)
        guard !order.isEmpty else { return }
        guard let ref = highlightedRef, let index = order.firstIndex(where: { $0.ref == ref }) else {
            return highlight(order.first { !$0.isAllDay && $0.end > now } ?? order.last)
        }
        switch direction {
        case .up: highlight(order[max(index - 1, 0)])
        case .down: highlight(order[min(index + 1, order.count - 1)])
        case .left, .right:
            guard let day = days.firstIndex(where: { $0.contains { $0.ref == ref } }) else { return }
            let other = direction == .left ? days[..<day].last : days[(day + 1)...].first
            highlight(other.flatMap { nearest(to: order[index], among: $0) })
        }
    }

    private func highlight(_ event: Event?) {
        guard let event else { return }
        highlightedRef = event.ref
        if panel != nil { open(event) }
        reveal(event.start)
    }

    /// The days with Events; each Event once, on the first day it shows.
    private var shownDays: [[Event]] {
        let days = mode == .week ? week.days : month.weeks.flatMap(\.self)
        var seen: Set<EventRef> = []
        return days.map { day in day.events(of: events).filter { seen.insert($0.ref).inserted } }.filter { !$0.isEmpty }
    }

    /// The Event at the most similar time of its day.
    private func nearest(to event: Event, among others: [Event]) -> Event? {
        let time = timeOfDay(event)
        return others.min { abs(timeOfDay($0) - time) < abs(timeOfDay($1) - time) }
    }

    private func timeOfDay(_ event: Event) -> Double {
        event.isAllDay
            ? -1 : event.start.timeIntervalSince(Day(containing: event.start, in: timeZone).start(in: timeZone))
    }
}
