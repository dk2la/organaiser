import Foundation

/// Keeps the morning Planned-date notifications in step with the Tracker data: one notification
/// per day that has planned Tasks, at the user's notification time, listing those Tasks.
/// Days with nothing planned get none, and a device where the user turned it off gets none at all
/// (it is a per-device choice, so the notification need not come on the Mac and the iPhone).
///
/// The apps call `run()` once at launch; it reschedules whenever the Tracker data changes
/// (by a command here or by sync). Changing the time with `setTime(_:)` reschedules too.
public actor PlannedDateNotifier {
    /// The system keeps at most 64 pending notifications per app; stay below that.
    public static let maximumScheduledDays = 60

    private let commands: CommandLayer
    private let scheduler: any NotificationScheduler
    private let clock: any WallClock
    private let timeStore: any NotificationTimeStore
    private var hasRequestedAuthorization = false

    public init(
        commands: CommandLayer,
        scheduler: any NotificationScheduler,
        clock: any WallClock,
        timeStore: any NotificationTimeStore
    ) {
        self.commands = commands
        self.scheduler = scheduler
        self.clock = clock
        self.timeStore = timeStore
    }

    /// The time of day the notification fires.
    public var time: NotificationTime { timeStore.load() }

    /// Whether this device shows the morning notification.
    public var isEnabled: Bool { timeStore.isEnabled() }

    /// Turns the notification on or off on this device and reschedules (off removes every one).
    public func setEnabled(_ enabled: Bool) async {
        timeStore.setEnabled(enabled)
        await reschedule()
    }

    /// Saves a new notification time and reschedules every notification for it.
    public func setTime(_ newTime: NotificationTime) async {
        timeStore.save(newTime)
        await reschedule()
    }

    /// Reschedules now, then again after every change of the Tracker data, until cancelled.
    public func run() async {
        let updates = await commands.updates(ignoring: .besideTasks)  // Subscribe first so no change is missed.
        await reschedule()
        for await _ in updates {
            await reschedule()
        }
    }

    /// Replaces the scheduled notifications with ones for the current planned Tasks.
    /// Asks for notification permission the first time any Task is planned. When the notification is
    /// off on this device, removes every scheduled one.
    public func reschedule() async {
        guard isEnabled else {
            await scheduler.replacePlannedNotifications(with: [])
            return
        }
        guard let planned = try? await commands.execute(ListPlannedTasks(), as: .user) else { return }
        if !planned.isEmpty, !hasRequestedAuthorization {
            hasRequestedAuthorization = true
            await scheduler.requestAuthorization()
        }
        let now = clock.now
        let timeZone = clock.timeZone
        let notificationTime = time
        let notifications = planned.compactMap { plannedDay -> PlannedNotification? in
            let fireDate = notificationTime.date(on: plannedDay.day, in: timeZone)
            guard fireDate > now, !plannedDay.tasks.isEmpty else { return nil }
            return Self.notification(for: plannedDay, at: fireDate)
        }
        await scheduler.replacePlannedNotifications(with: Array(notifications.prefix(Self.maximumScheduledDays)))
    }

    static func notification(for plannedDay: PlannedDay, at fireDate: Date) -> PlannedNotification {
        PlannedNotification(
            id: PlannedNotification.idPrefix + plannedDay.day.description,
            day: plannedDay.day,
            fireDate: fireDate,
            title: "Planned for today",
            body: plannedDay.tasks.map { "\($0.key) \($0.title)" }.joined(separator: "\n")
        )
    }
}
