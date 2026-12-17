import Foundation
import Observation
import OrganaiserCore

/// State of the notification settings: the time of the morning Planned-date notification.
@MainActor
@Observable
final class NotificationSettingsModel {
    private let notifier: PlannedDateNotifier
    /// The notification time as a date today (only its hour and minute count), for a time picker.
    private(set) var time = NotificationTime.defaultMorning.date(
        on: Day(containing: Date(), in: .current), in: .current)

    init(notifier: PlannedDateNotifier) {
        self.notifier = notifier
    }

    func load() async {
        let stored = await notifier.time
        time = stored.date(on: Day(containing: Date(), in: .current), in: .current)
    }

    /// Saves the picked time and reschedules the notifications for it.
    func setTime(_ date: Date) {
        time = date
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        let picked = NotificationTime(hour: parts.hour ?? 9, minute: parts.minute ?? 0)
        _Concurrency.Task { await notifier.setTime(picked) }
    }
}
