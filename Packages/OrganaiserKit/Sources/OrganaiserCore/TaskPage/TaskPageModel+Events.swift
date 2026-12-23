import Foundation

/// Where the Task meets the calendar, and the Capture it came from.
extension TaskPageModel {
    /// The calendars a new Event can go into, by title.
    public var writableCalendars: [CalendarInfo] {
        calendars.filter(\.isWritable).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Reads the Task's Events and the calendars again, e.g. after an Event was edited.
    public func refreshEvents() async {
        let links = details?.task.eventLinks ?? []
        loadedEventLinks = links
        do {
            linkedEvents = try await commands.execute(ListTaskEvents(task: reference), as: .user)
            calendars = try await commands.execute(ListCalendars(), as: .user)
            calendarMessage = nil
        } catch {
            linkedEvents = []
            calendarMessage = error.localizedDescription
        }
    }

    /// Creates an Event for the Task. Returns the error message, or nil when it was scheduled.
    public func schedule(calendarID: String, start: Date, end: Date) async -> String? {
        do {
            _ = try await perform(ScheduleTask(task: reference, calendarID: calendarID, start: start, end: end))
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Removes the Task's link to an Event, e.g. a dead link to one deleted in the calendar.
    public func removeLink(_ link: EventLink) async {
        await run(RemoveEventLink(task: reference, eventID: link.eventID))
    }

    /// Finds the Capture the Task was created from. That never changes, so once is enough.
    func findCaptureSource() async {
        do {
            captureSource = try await commands.execute(ListCaptures(), as: .user).first { capture in
                capture.createdItems.contains { $0.itemID == taskID }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
