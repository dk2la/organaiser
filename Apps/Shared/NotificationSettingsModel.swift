import Foundation
import Observation
import OrganaiserCore

/// State of the notification settings: whether this device shows the morning Planned-date notification,
/// and its time.
@MainActor
@Observable
final class NotificationSettingsModel {
    private let notifier: PlannedDateNotifier
    /// The notification time as a date today (only its hour and minute count), for a time picker.
    private(set) var time = NotificationTime.defaultMorning.date(
        on: Day(containing: Date(), in: .current), in: .current)

    /// Whether this device shows the notification.
    private(set) var isEnabled = false

    init(notifier: PlannedDateNotifier) {
        self.notifier = notifier
    }

    func load() async {
        let stored = await notifier.time
        time = stored.date(on: Day(containing: Date(), in: .current), in: .current)
        isEnabled = await notifier.isEnabled
    }

    /// Turns the notification on or off on this device.
    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        _Concurrency.Task { await notifier.setEnabled(enabled) }
    }

    /// Saves the picked time and reschedules the notifications for it.
    func setTime(_ date: Date) {
        time = date
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        let picked = NotificationTime(hour: parts.hour ?? 9, minute: parts.minute ?? 0)
        _Concurrency.Task { await notifier.setTime(picked) }
    }
}
