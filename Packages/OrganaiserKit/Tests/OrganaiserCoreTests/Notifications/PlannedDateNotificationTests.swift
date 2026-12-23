import Foundation
import OrganaiserCore
import Testing

/// The morning notification: one per day with planned Tasks, at the configured time, listing them.
struct PlannedDateNotificationTests {
    /// 2026-12-17 12:00 in Moscow (the clock's time zone).
    static let now = Date(timeIntervalSince1970: 1_797_498_000)
    let today = Day(year: 2026, month: 12, day: 17)
    let moscow = TimeZone(identifier: "Europe/Moscow") ?? .gmt

    struct Setup {
        let commands: CommandLayer
        let scheduler: InMemoryNotificationScheduler
        let notifier: PlannedDateNotifier
    }

    func makeSetup(time: NotificationTime = .defaultMorning, isEnabled: Bool = true) -> Setup {
        let clock = FixedWallClock(now: Self.now)
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: clock)
        let scheduler = InMemoryNotificationScheduler()
        let notifier = PlannedDateNotifier(
            commands: commands, scheduler: scheduler, clock: clock,
            timeStore: InMemoryNotificationTimeStore(time, isEnabled: isEnabled))
        return Setup(commands: commands, scheduler: scheduler, notifier: notifier)
    }

    /// 2026-12-<day> at hour:minute in Moscow.
    func moscowDate(day: Int, hour: Int, minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = moscow
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))
            ?? .distantPast
    }

    @Test func oneNotificationAtNineListsTheDaysTasks() async throws {
        let setup = makeSetup()
        _ = try await setup.commands.execute(CreateTask(title: "Write the report"), as: .user)
        _ = try await setup.commands.execute(CreateTask(title: "Call Anna"), as: .user)
        let tomorrow = today.adding(days: 1)
        try await setup.commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: tomorrow), as: .user)
        try await setup.commands.execute(SetTaskPlannedDate(task: "T-2", plannedDate: tomorrow), as: .user)

        await setup.notifier.reschedule()

        let pending = await setup.scheduler.pending
        #expect(pending.count == 1)
        let notification = try #require(pending.first)
        #expect(notification.fireDate == moscowDate(day: 18, hour: 9))
        #expect(notification.title == "Planned for today")
        #expect(notification.body == "T-1 Write the report\nT-2 Call Anna")
    }

    @Test(arguments: [Status.done, Status.canceled])
    func aCompletedOrCanceledTaskIsNotInTheNotification(closed: Status) async throws {
        let setup = makeSetup()
        _ = try await setup.commands.execute(CreateTask(title: "Write the report"), as: .user)
        try await setup.commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: today.adding(days: 1)), as: .user)
        _ = try await setup.commands.execute(MoveTask(task: "T-1", statusID: closed.id), as: .user)

        await setup.notifier.reschedule()

        #expect(await setup.scheduler.pending.isEmpty)
    }

    @Test func aDeviceWithTheNotificationOffSchedulesNothingAndAsksForNoPermission() async throws {
        let setup = makeSetup(isEnabled: false)
        _ = try await setup.commands.execute(CreateTask(title: "Write the report"), as: .user)
        try await setup.commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: today.adding(days: 1)), as: .user)

        await setup.notifier.reschedule()

        #expect(await setup.scheduler.pending.isEmpty)
        #expect(await setup.scheduler.authorizationRequests == 0)
    }

    @Test func turningTheNotificationOnAndOffSchedulesAndRemovesIt() async throws {
        let setup = makeSetup(isEnabled: false)
        _ = try await setup.commands.execute(CreateTask(title: "Write the report"), as: .user)
        try await setup.commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: today.adding(days: 1)), as: .user)

        await setup.notifier.setEnabled(true)
        #expect(await setup.notifier.isEnabled)
        #expect(await setup.scheduler.pending.count == 1)

        await setup.notifier.setEnabled(false)
        #expect(await setup.scheduler.pending.isEmpty)
    }

    @Test func eachPlannedDayGetsItsOwnNotificationAndEmptyDaysNone() async throws {
        let setup = makeSetup()
        _ = try await setup.commands.execute(CreateTask(title: "Write the report"), as: .user)
        _ = try await setup.commands.execute(CreateTask(title: "Call Anna"), as: .user)
        try await setup.commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: today.adding(days: 1)), as: .user)
        try await setup.commands.execute(SetTaskPlannedDate(task: "T-2", plannedDate: today.adding(days: 3)), as: .user)

        await setup.notifier.reschedule()

        let pending = await setup.scheduler.pending
        #expect(pending.map(\.fireDate) == [moscowDate(day: 18, hour: 9), moscowDate(day: 20, hour: 9)])
        #expect(pending.map(\.body) == ["T-1 Write the report", "T-2 Call Anna"])
    }

    @Test func nothingIsScheduledWhenNothingIsPlanned() async throws {
        let setup = makeSetup()
        _ = try await setup.commands.execute(CreateTask(title: "Write the report"), as: .user)
        try await setup.commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: today.adding(days: 1)), as: .user)
        await setup.notifier.reschedule()

        try await setup.commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: nil), as: .user)
        await setup.notifier.reschedule()

        #expect(await setup.scheduler.pending.isEmpty)
    }

    @Test func todaysNotificationIsSkippedOnceItsTimeHasPassed() async throws {
        let setup = makeSetup()  // It is 12:00; the notification time is 09:00.
        _ = try await setup.commands.execute(CreateTask(title: "Write the report"), as: .user)
        try await setup.commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: today), as: .user)

        await setup.notifier.reschedule()

        #expect(await setup.scheduler.pending.isEmpty)
    }

    @Test func todaysNotificationIsScheduledWhileItsTimeIsAhead() async throws {
        let setup = makeSetup(time: NotificationTime(hour: 18, minute: 30))
        _ = try await setup.commands.execute(CreateTask(title: "Write the report"), as: .user)
        try await setup.commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: today), as: .user)

        await setup.notifier.reschedule()

        #expect(await setup.scheduler.pending.map(\.fireDate) == [moscowDate(day: 17, hour: 18, minute: 30)])
    }

    @Test func changingTheTimeReschedulesAndIsRemembered() async throws {
        let setup = makeSetup()
        _ = try await setup.commands.execute(CreateTask(title: "Write the report"), as: .user)
        try await setup.commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: today.adding(days: 1)), as: .user)
        await setup.notifier.reschedule()

        await setup.notifier.setTime(NotificationTime(hour: 7, minute: 15))

        #expect(await setup.scheduler.pending.map(\.fireDate) == [moscowDate(day: 18, hour: 7, minute: 15)])
        #expect(await setup.notifier.time == NotificationTime(hour: 7, minute: 15))
    }

    @Test func theDefaultTimeIsNine() {
        #expect(NotificationTime.defaultMorning == NotificationTime(hour: 9, minute: 0))
        #expect(InMemoryNotificationTimeStore().load() == NotificationTime(hour: 9, minute: 0))
    }

    @Test func permissionIsAskedForWhenTheFirstPlannedDateIsSet() async throws {
        let setup = makeSetup()
        _ = try await setup.commands.execute(CreateTask(title: "Write the report"), as: .user)
        await setup.notifier.reschedule()
        #expect(await setup.scheduler.authorizationRequests == 0)

        try await setup.commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: today), as: .user)
        await setup.notifier.reschedule()

        #expect(await setup.scheduler.authorizationRequests == 1)
    }

    @Test func notificationsFollowChangesWhileTheNotifierRuns() async throws {
        let setup = makeSetup()
        _ = try await setup.commands.execute(CreateTask(title: "Write the report"), as: .user)
        let running = _Concurrency.Task { await setup.notifier.run() }
        defer { running.cancel() }

        try await setup.commands.execute(SetTaskPlannedDate(task: "T-1", plannedDate: today.adding(days: 1)), as: .user)

        let pending = await setup.scheduler.waitForPending { !$0.isEmpty }
        #expect(pending.map(\.body) == ["T-1 Write the report"])
    }
}
