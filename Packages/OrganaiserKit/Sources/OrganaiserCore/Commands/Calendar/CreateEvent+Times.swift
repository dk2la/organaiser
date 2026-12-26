import Foundation

/// Changing when a proposed Event takes place, one field at a time.
extension CreateEvent {
    /// The Event starts at `start` and stays as long as it is.
    public mutating func move(to start: Date) {
        end = start.addingTimeInterval(end.timeIntervalSince(self.start))
        self.start = start
    }

    /// The Event starts on `day`, at the same time of day, and stays as long as it is.
    public mutating func move(to day: Day, in timeZone: TimeZone) {
        let first = Day(containing: start, in: timeZone)
        let days = Int(day.start(in: .gmt).timeIntervalSince(first.start(in: .gmt)) / (24 * 3600))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        // In days, not in hours: a day on which the clocks change is shorter or longer.
        guard let start = calendar.date(byAdding: .day, value: days, to: start),
              let end = calendar.date(byAdding: .day, value: days, to: end) else { return }
        (self.start, self.end) = (start, end)
    }

    /// The Event ends at the time of day of `time`: the next one after its start, unless it goes on for days.
    public mutating func setTimeOfEnd(_ time: Date, in timeZone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let isLong = end.timeIntervalSince(start) > 24 * 3600
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        end = isLong && time > start
            ? time : calendar.nextDate(after: start, matching: parts, matchingPolicy: .nextTime) ?? end
    }

    /// The whole days the Event is on, or an hour from nine in the morning of its first day.
    public mutating func setAllDay(_ isAllDay: Bool, in timeZone: TimeZone) {
        guard isAllDay != self.isAllDay else { return }
        self.isAllDay = isAllDay
        let first = Day(containing: start, in: timeZone)
        if isAllDay {
            // One that ends at midnight is not on the day that begins then.
            let last = Day(containing: max(end.addingTimeInterval(-1), start), in: timeZone)
            start = first.start(in: timeZone)
            end = last.adding(days: 1).start(in: timeZone)
        } else {
            start = first.start(in: timeZone).addingTimeInterval(9 * 3600)
            end = start.addingTimeInterval(3600)
        }
    }
}
