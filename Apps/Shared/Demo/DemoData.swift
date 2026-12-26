#if DEBUG
import Foundation
import OrganaiserCore

/// The made-up data of `Demo`, created with commands on the days before today, so its dates never get old.
enum DemoData {
    static let calendars = [
        CalendarInfo(id: "personal", title: "Personal", color: color(0x2b, 0x9a, 0x5a), isWritable: true),
        CalendarInfo(id: "work", title: "Work", color: color(0x5e, 0x6a, 0xd2), isWritable: true)
    ]

    /// The week of the redesign prototype, in the week of `now`: on its Tuesday, Thursday and Friday.
    static func events(now: Date = Date()) -> [Event] {
        let week = CalendarWeek(containing: now, timeZone: .current, firstWeekday: 2)
        func event(_ title: String, in calendar: String, day: Int, from start: Double, to end: Double) -> Event {
            let midnight = week.days[day].start
            return Event(
                ref: EventRef(eventID: "demo-\(day)"), calendarID: calendar, title: title,
                start: midnight.addingTimeInterval(start * 3_600), end: midnight.addingTimeInterval(end * 3_600))
        }
        return [
            event("Design review", in: "work", day: 1, from: 10, to: 11),
            event("Lunch with Max", in: "personal", day: 3, from: 13, to: 14.5),
            event("Run", in: "personal", day: 4, from: 17, to: 18)
        ]
    }

    private static func color(_ red: Double, _ green: Double, _ blue: Double) -> CalendarColor {
        CalendarColor(red: red / 255, green: green / 255, blue: blue / 255)
    }

    /// The made-up repository the Project ORG is connected to; `records` fills it.
    static let gitHub = FakeGitHubClient()

    static func records(
        calendar: InMemoryCalendarStore, moreTasks: Int, now: Date = Date()
    ) async throws -> [TrackerRecord] {
        let clock = FixedWallClock(now: now.addingTimeInterval(-20 * 86_400), timeZone: .current)
        let store = InMemoryTrackerStore()
        let maker = DemoMaker(
            commands: CommandLayer(
                store: store, calendar: calendar, clock: clock, gitHub: GitHubReader(client: gitHub, clock: clock)),
            clock: clock,
            today: Day(containing: now, in: .current))
        try await maker.makeProjects()
        try await maker.makeTasks(more: moreTasks)
        clock.advance(by: now.timeIntervalSince(clock.now) - 3_600)
        try await maker.makeDetails()
        try await maker.makeSavedViews()
        try await maker.makeEpic()
        try await maker.makePullRequests(in: gitHub)
        // Stored directly: no command makes a Capture as they were before dictated Notes.
        try await store.apply([.save(.capture(try await maker.oldCapture(at: now.addingTimeInterval(-3 * 86_400))))])
        return try await store.load()
    }
}

private struct DemoMaker {
    let commands: CommandLayer
    let clock: FixedWallClock
    let today: Day

    func makeProjects() async throws {
        try await run(CreateProject(name: "Organaiser", key: "ORG"))
        try await run(CreateProject(name: "Flat renovation", key: "HOME"))
        try await run(CreateProject(name: "Learning", key: "LEARN"))
        try await run(CreateStatus(name: "In Review", category: .started, projectKey: "ORG"))
    }

    func makeTasks(more: Int) async throws {
        try await add([
            task("Sync engine drops the last edit when the Mac goes to sleep", "ORG", status: "In Progress",
                 priority: .high, deadline: -1, planned: 0),
            task("Show the list and the board as two layouts of one view", "ORG", status: "In Progress",
                 priority: .high, planned: 0),
            task("Rewrite the import so that a Tracker file of any earlier version can be read, merged with what is "
                + "already in iCloud and undone", "ORG", status: "In Progress", deadline: 4),
            task("Check that the renamed Statuses are still there on the second device", "ORG",
                 status: "In Review", priority: .medium, deadline: 6),
            task("Tidy up the release notes", "ORG", status: "In Review"),
            task("Publish the TestFlight build", "ORG", status: "To Do", priority: .urgent, deadline: 0),
            task("Write down how the CloudKit schema is deployed", "ORG", status: "To Do", planned: 1),
            task("Ask for feedback on the new sidebar", "ORG", status: "To Do", priority: .low, deadline: 12),
            task("Set up the repository", "ORG", status: "Done"),
            task("Support for the Touch Bar", "ORG", status: "Canceled")
        ])
        try await add(backlog.map { task($0.0, "ORG", priority: $0.1) })
        try await add([
            task("Choose tiles for the bathroom", "HOME", status: "In Progress", priority: .medium, planned: -1),
            task("Call the electrician back", "HOME", status: "To Do", priority: .high, deadline: 0, planned: 0),
            task("Order the windows", "HOME", status: "To Do", deadline: 3),
            task("Buy the paint", "HOME"),
            task("Agree on the kitchen plan", "HOME", status: "Done")
        ])
        try await add([
            task("Read the chapter on structured concurrency", "LEARN", status: "In Progress"),
            task("Learn to bake sourdough", "LEARN", priority: .low)
        ])
        try await add([
            task("Renew the passport", status: "To Do", priority: .urgent, deadline: -3),
            task("Pay the electricity bill", status: "To Do", deadline: 0),
            task("See the doctor", planned: 0),
            task("Ask Maria about the lease", priority: .low, deadline: 40),
            task("Cancel the gym membership", status: "Done"),
            task("Move the design tokens into the shared package", "ORG", status: "Done", priority: .medium,
                 deadline: -2),
            task("Find out why the widget does not refresh", "ORG", status: "Done"),
            task("Animate the app icon", "ORG", status: "Canceled")
        ])
        for start in stride(from: 1, through: more, by: 500) {
            try await add((start...min(more, start + 499)).map {
                task("Made-up Task number \($0)", "ORG", priority: $0.isMultiple(of: 5) ? .low : nil)
            })
        }
    }

    /// What an open Task shows besides its properties.
    func makeDetails() async throws {
        let task = "ORG-1"
        try await run(EditTask(
            task: task, title: "Sync engine drops the last edit when the Mac goes to sleep",
            description: """
                The last edit before the lid closes is sent only after the next one.

                - Happens on battery only
                - The iPhone is not affected
                """))
        for title in ["Reproduce it with a short sleep", "Send pending changes before sleeping", "Add a test"] {
            try await run(AddChecklistItem(task: task, title: title))
        }
        if let first = try await commands.execute(GetTask(task: task), as: .user).task.checklistItems.first {
            try await run(SetChecklistItemDone(task: task, item: first.id, isDone: true))
        }
        let start = today.start(in: .current).addingTimeInterval(15 * 3_600)
        try await run(ScheduleTask(
            task: task, calendarID: "personal", start: start, end: start.addingTimeInterval(5_400)))
        try await run(CreateNote(
            title: "Ideas for January", body: "- A weekend in the mountains\n- Sort the old photos"))
        try await run(CreateNote(
            title: "Kitchen measurements", body: "Worktop 240 × 62 cm, window sill at 91 cm.", projectKey: "HOME"))
        try await run(CreateNote(title: "How Notes should feel", body: """
            Open the page and write. The first line is the title, and everything is saved by itself.

            ## What annoys me
            - [x] Six steps to write one line
            - [ ] Losing the cursor after Save

            > A Note is just text.
            """, projectKey: "ORG"))
        try await run(CreateNote(
            title: "Meeting notes", body: "Ship the Tracker first, then the Calendar.", projectKey: "ORG"))
        try await fillTrash()
    }

    private func fillTrash() async throws {
        clock.advance(by: 60)
        let note = try await commands.execute(CreateNote(title: "Old packing list", body: "Tent, stove"), as: .user)
        try await run(DeleteNote(note: note.id))
        for (title, project) in [("Buy a second monitor", nil), ("Try the old icon again", "ORG")] {
            clock.advance(by: 60)
            let task = try await commands.execute(CreateTask(title: title, projectKey: project), as: .user)
            try await run(DeleteTask(task: task.id.uuidString))
        }
    }

    /// A Capture from before dictated Notes: it names no Note, one Proposal is added and the others are undecided.
    func oldCapture(at date: Date) async throws -> Capture {
        let paint = CreateTask(title: "Compare two shades of white for the hall", projectKey: "HOME")
        let task = try await commands.execute(paint, as: .user)
        var added = Proposal(id: UUID(), command: .createTask(paint), state: .confirmed)
        added.createdItem = .task(id: task.id, key: task.key)
        let visit = today.adding(days: 2).start(in: .current).addingTimeInterval(11 * 3_600)
        let undecided: [ProposedCommand] = [
            .createTask(CreateTask(
                title: "Measure the hall", projectKey: "HOME", plannedDate: today.adding(days: 1))),
            .createEvent(CreateEvent(
                calendarID: nil, title: "Painter comes to look", start: visit, end: visit.addingTimeInterval(3_600))),
            .createNote(CreateNote(title: "Questions for the painter", body: "How long does it dry?")),
            .createProject(CreateProject(name: "Hall", key: "HALL"))
        ]
        return Capture(
            id: UUID(),
            transcript: "The hall is next. I have to measure it tomorrow and compare two shades of white, and the "
                + "painter comes to look at it at eleven. I should write down what to ask them",
            createdAt: date, status: .processed,
            proposals: [added] + undecided.map { Proposal(id: UUID(), command: $0, state: .pending) })
    }

    func makeSavedViews() async throws {
        let open = TaskCondition(.statusCategory, .isNot, ["completed", "canceled"])
        let urgent = TaskCondition(.priority, .isOneOf, ["urgent", "high"])
        try await run(CreateSavedView(
            name: "Hot", icon: .flame, isPinned: true, settings: ViewSettings(query: ViewQuery(
                filter: TaskFilter(conditions: [open, urgent]), grouping: .project, ordering: .priority))))
        try await run(CreateSavedView(
            name: "Home", icon: .home, isPinned: true, settings: ViewSettings(
                query: ViewQuery(filter: .project("HOME"), grouping: .status), layout: .board)))
        try await run(CreateSavedView(name: "Everything by priority", settings: ViewSettings(
            query: ViewQuery(grouping: .priority))))
    }

    /// What GitHub has about the Tasks of ORG.
    func makePullRequests(in gitHub: FakeGitHubClient) async throws {
        let repository = GitHubRepository(owner: "acme", name: "organaiser")
        let pullRequests = [
            pullRequest(41, "Send pending changes before the Mac sleeps", branch: "org-1-send-pending-changes",
                        isReviewRequested: true, hoursAgo: 2),
            pullRequest(38, "Reproduce the lost edit in a test", body: "Part of ORG-1", branch: "lost-edit-test",
                        state: .merged, hoursAgo: 30),
            pullRequest(44, "Try to fix the lost edit (ORG-1)", branch: "patch-1", hoursAgo: 5, by: .other),
            pullRequest(42, "ORG-2: one view, two layouts", branch: "layouts", isDraft: true, hoursAgo: 4),
            pullRequest(35, "Release notes", branch: "org-5-release-notes", state: .closed, hoursAgo: 50)
        ]
        await gitHub.set(pullRequests.compactMap(\.self), in: repository)
        try await run(ConnectRepository(projectKey: "ORG", repository: repository.description))
        try await run(RefreshGitHub())
        try await makeIssues(in: gitHub, repository)
    }

    private func makeIssues(in gitHub: FakeGitHubClient, _ repository: GitHubRepository) async throws {
        guard let address = URL(string: "https://github.com/acme/organaiser/issues/47") else { return }
        let updated = clock.now.addingTimeInterval(-3_600)
        await gitHub.set(
            [GitHubIssue(
                id: 47, number: 47, title: "The week view jumps back to today after a while",
                body: "Open an earlier week and leave the window alone for a few minutes.\n\nIt shows this week again.",
                address: address, labels: [GitHubLabel(name: "bug", color: "d73a4a")],
                createdAt: updated, updatedAt: updated)],
            in: repository)
        try await run(SetIssueSync(
            projectKey: "ORG", repository: repository.description, isOn: true, includesOlder: true))
        clock.advance(by: 60)
        try await run(SyncGitHubIssues())
    }

    private func pullRequest(
        _ number: Int, _ title: String, body: String = "", branch: String, state: GitHubPullRequest.State = .open,
        isDraft: Bool = false, isReviewRequested: Bool = false, hoursAgo: Double,
        by author: GitHubAuthorAssociation = .owner
    ) -> GitHubPullRequest? {
        guard let address = URL(string: "https://github.com/acme/organaiser/pull/\(number)") else { return nil }
        let updated = clock.now.addingTimeInterval(-hoursAgo * 3_600)
        return GitHubPullRequest(
            id: number, number: number, title: title, body: body, address: address, branch: branch,
            targetBranch: "develop", state: state, isDraft: isDraft, isReviewRequested: isReviewRequested,
            createdAt: updated.addingTimeInterval(-86_400), updatedAt: updated,
            mergedAt: state == .merged ? updated : nil, closedAt: state == .open ? nil : updated,
            authorAssociation: author)
    }

    private let backlog: [(String, Priority?)] = [
        ("Remember the width of the sidebar", nil), ("Export a Project as Markdown", .low),
        ("Search inside Notes from the palette", .medium), ("Open a Task from a notification", .medium),
        ("Show week numbers in the Calendar", nil), ("Say which device made a change", .low),
        ("Warn before the microphone turns on", .high), ("Drag a Note onto a Project", nil),
        ("Print a week", nil), ("Support reminders that repeat", .low), ("Faster start on older Macs", .medium),
        ("Copy a link to a Task", nil), ("Archive finished Projects", nil), ("Color-blind check of all charts", .low),
        ("Shorten the onboarding", nil), ("Spell-check Task titles", nil)
    ]

    private func task(
        _ title: String, _ projectKey: String? = nil, status: String? = nil, priority: Priority? = nil,
        deadline: Int? = nil, planned: Int? = nil
    ) -> NewTask {
        NewTask(title: title, fields: TaskFields(
            projectKey: projectKey, status: status, priority: priority,
            deadline: deadline.map(today.adding(days:)), plannedDate: planned.map(today.adding(days:))))
    }

    func makeEpic() async throws {
        try await run(CreateEpic(
            name: "One design for the whole app", projectKey: "ORG",
            description: "Notes, the Calendar and the settings look and work like the Tracker.", priority: .high,
            state: .inProgress, targetDay: today.adding(days: 30),
            milestones: [NewMilestone(name: "Mac", day: today.adding(days: 12)), NewMilestone(name: "iPhone")]))
        let stages = [("ORG-2", "Mac"), ("ORG-8", "Mac"), ("ORG-11", "Mac"), ("ORG-13", "Mac"), ("ORG-22", "iPhone")]
        try await run(UpdateTasks(stages.map { task, milestone in
            TaskUpdate(task: task, fields: TaskFields(epic: "One design for the whole app", milestone: milestone))
        }))
    }

    private func add(_ tasks: [NewTask]) async throws {
        // Three days pass between the calls: what the first ones close is too old to show.
        clock.advance(by: 3 * 86_400)
        try await run(CreateTasks(tasks))
    }

    private func run(_ command: some Command) async throws {
        clock.advance(by: 60)
        _ = try await commands.execute(command, as: .user)
    }
}
#endif
