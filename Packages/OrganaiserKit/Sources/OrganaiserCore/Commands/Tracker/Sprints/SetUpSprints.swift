/// Switches the sprints of a Project on or off and sets their rhythm. Each setting that is given is set; the others stay
/// as they are.
public struct SetUpSprints: Command {
    public static let name = "set_up_sprints"
    public static let summary = """
        Switch the sprints of a Project on or off, or change their settings; those left out stay as they are. Sprints \
        are numbered and follow each other by themselves. At the end of one its open Tasks go on to the next, except \
        those in Backlog, which leave it. Another length, start day or cooldown changes only sprints that have not \
        started. Switching off ends the current sprint; past ones stay in list_sprints. The sprints of the Tasks are \
        hidden and kept: switched on again, the next number follows and gets the open Tasks. Returns the same as \
        list_sprints. Put Tasks into a sprint with update_tasks.
        """
    public static let argumentDescriptions = [
        "projectKey": "The Project key (any case), e.g. ORG.",
        "isOn": "true switches sprints on, false off. A Project starts without them.",
        "weeks": "How many weeks a sprint lasts, 1 to 8; 2 at first.",
        "startDay": """
            The weekday on which sprints start; at first the day the user's weeks start on. The first sprint starts on \
            the next such day, or today if it is one.
            """,
        "cooldownWeeks": """
            How many weeks to leave between two sprints, 0 (at first) to 3. Tasks finished in them count for the \
            sprint before.
            """,
        "upcomingSprints": "How many sprints after the current one can be planned, 1 to 15; 2 at first.",
        "addsStarted": """
            Whether a Task without a sprint joins the current one when it moves to a Started Status (in a cooldown the \
            next one); off at first.
            """,
        "addsCompleted": """
            Whether a Task without a sprint joins the current one when it is completed (in a cooldown the one before); \
            off at first.
            """
    ]

    /// The Project key (any case).
    public var projectKey: String
    public var isOn: Bool?
    public var weeks: Int?
    public var startDay: Weekday?
    public var cooldownWeeks: Int?
    public var upcomingSprints: Int?
    public var addsStarted: Bool?
    public var addsCompleted: Bool?

    public init(
        projectKey: String, isOn: Bool? = nil, weeks: Int? = nil, startDay: Weekday? = nil, cooldownWeeks: Int? = nil,
        upcomingSprints: Int? = nil, addsStarted: Bool? = nil, addsCompleted: Bool? = nil
    ) {
        self.projectKey = projectKey
        self.isOn = isOn
        self.weeks = weeks
        self.startDay = startDay
        self.cooldownWeeks = cooldownWeeks
        self.upcomingSprints = upcomingSprints
        self.addsStarted = addsStarted
        self.addsCompleted = addsCompleted
    }

    public func execute(in context: inout CommandContext) throws(CommandError) -> ProjectSprints {
        let project = try context.state.requireProject(withKey: projectKey)
        try Self.check(weeks, in: SprintPlan.weeksAllowed, "weeks", "A sprint lasts")
        try Self.check(cooldownWeeks, in: SprintPlan.cooldownAllowed, "cooldownWeeks", "The weeks between sprints are")
        try Self.check(upcomingSprints, in: SprintPlan.upcomingAllowed, "upcomingSprints", "The upcoming sprints are")

        var plan = context.state.sprintPlan(of: project.id) ?? SprintPlan(projectID: project.id, rhythms: [])
        if isOn == false {
            guard weeks == nil, startDay == nil, cooldownWeeks == nil else {
                throw .validation(field: "isOn", message: "Switch sprints off or change their rhythm, not both.")
            }
            if plan.isOn { plan.stop(at: context.now) }
        } else {
            guard plan.isOn || isOn == true else {
                throw .validation(field: "isOn", message: """
                    Project \(project.key) does not use sprints. Give isOn true to switch them on.
                    """)
            }
            setRhythm(of: &plan, in: context)
        }
        plan.upcomingSprints = upcomingSprints ?? plan.upcomingSprints
        plan.addsStarted = addsStarted ?? plan.addsStarted
        plan.addsCompleted = addsCompleted ?? plan.addsCompleted
        let isKnown = context.state.sprintPlans[plan.id] != nil
        if isKnown || isOn == true { context.state.sprintPlans[plan.id] = plan }
        // Switching off ended a sprint.
        context.sprintIndex = nil
        return context.sprints(of: project)
    }

    /// Giving the rhythm that already is one changes nothing, but for the time zone: that is how a user who moved gets
    /// the sprints of the new place.
    private func setRhythm(of plan: inout SprintPlan, in context: CommandContext) {
        let old = plan.settings
        if let old, plan.isOn {
            guard weeks != nil || startDay != nil || cooldownWeeks != nil else { return }
            guard (weeks ?? old.weeks, startDay ?? old.startDay, cooldownWeeks ?? old.cooldownWeeks)
                    != (old.weeks, old.startDay, old.cooldownWeeks) || context.timeZone.identifier != old.timeZone
            else { return }
        }
        plan.setRhythm(
            weeks: weeks ?? old?.weeks ?? SprintPlan.defaultWeeks,
            startDay: startDay ?? old?.startDay ?? Weekday(calendarWeekday: context.firstWeekday) ?? .monday,
            cooldownWeeks: cooldownWeeks ?? old?.cooldownWeeks ?? 0, timeZone: context.timeZone, at: context.now)
    }

    private static func check(
        _ value: Int?, in allowed: ClosedRange<Int>, _ field: String, _ what: String
    ) throws(CommandError) {
        guard let value, !allowed.contains(value) else { return }
        throw .validation(field: field, message: "\(what) \(allowed.lowerBound) to \(allowed.upperBound).")
    }
}
