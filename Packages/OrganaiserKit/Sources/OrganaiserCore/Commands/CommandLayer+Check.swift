extension CommandLayer {
    /// Why `command` would fail now, as `actor`; nil when it would work. It runs on a copy of the data, so nothing
    /// changes, and the Activity log and undo know nothing of it. Only for commands that change the Tracker's data:
    /// one that writes to the calendar would do that.
    public func problem<C: Command>(with command: C, as actor: Actor) async -> CommandError? {
        await startRunning()
        defer { finishRunning() }
        let now = clock.now
        do throws(CommandError) {
            var context = CommandContext(
                state: try await rolledOverState(at: now, saving: false).state, now: now, timeZone: clock.timeZone,
                firstWeekday: clock.firstWeekday, locale: clock.locale, actor: actor,
                calendar: InMemoryCalendarStore(), ownChanges: [])
            _ = try await command.execute(in: &context)
            return nil
        } catch {
            return error
        }
    }
}
