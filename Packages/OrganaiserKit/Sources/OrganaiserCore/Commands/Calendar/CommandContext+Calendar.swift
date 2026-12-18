extension CommandContext {
    /// Throws `CommandError.calendarAccess` unless the user has granted access to their calendars.
    /// Every calendar command calls it before using `calendar`.
    public func requireCalendarAccess() async throws(CommandError) {
        let authorization = await calendar.authorization()
        guard authorization == .granted else { throw .calendarAccess(authorization) }
    }
}
