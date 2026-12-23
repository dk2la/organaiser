import Foundation
import OrganaiserCore
import Testing

/// Views stay fast with 5,000 Tasks.
struct ViewVolumeTests {
    private static let count = 5_000
    /// In a debug build a query takes about 0.07 seconds; with a step that compares the Tasks with each other it
    /// takes 4 or more. The limit leaves room for a slow or busy Mac and still catches that.
    private static let limit = Duration.seconds(1)

    @Test func aViewOfFiveThousandTasksIsNotFarSlowerThanExpected() async throws {
        let commands = CommandLayer(
            store: InMemoryTrackerStore(records: Self.records), clock: FixedWallClock(now: day(0, hour: 10)))
        _ = try await commands.execute(ListProjects(), as: .user)  // Loads the data.
        let filter = TaskFilter(match: .any, conditions: [TaskCondition(.priority, .hasNone)], groups: [
            TaskFilter(conditions: [
                TaskCondition(.statusCategory, .isNot, ["canceled"]), TaskCondition(.created, .before, ["today"]),
                TaskCondition(.text, .includesAny, ["Task"]), TaskCondition(.relation, .includesNone, ["duplicate"])
            ])
        ])

        for ordering in TaskOrdering.allCases {
            let query = ViewQuery(
                filter: filter, grouping: .project, subgrouping: .deadline, ordering: ordering, closed: .all,
                showsEmptyGroups: true)
            var fastest = Duration.seconds(1_000)
            // On a busy Mac a single run can be held up; an algorithm that is too slow is slow every time.
            for _ in 0..<5 where fastest >= Self.limit {
                let clock = ContinuousClock()
                let start = clock.now
                let view = try await commands.execute(ListTasks(query), as: .user)
                fastest = min(fastest, start.duration(to: clock.now))
                #expect(view.count == Self.count)
                #expect(view.groups.count == 11)
                #expect(!view.blockedTaskIDs.isEmpty)
            }
            try #require(fastest < Self.limit, "ordered by \(ordering.rawValue)")
        }
    }

    /// Ten Projects and no Project, every priority, 60 Deadlines, and a Relation and an Activity log entry per Task.
    private static var records: [TrackerRecord] {
        let start = day(-400)
        let projects = (0..<10).map {
            Project(id: UUID(), name: "Project \($0)", key: "P\($0)A", createdAt: start)
        }
        let priorities = [nil] + Priority.allCases.map(Optional.some)
        let tasks = (0..<count).map { number in
            let project = number % 11 == 0 ? nil : projects[number % 10]
            return Task(
                id: UUID(), key: TaskKey(prefix: project?.key ?? "T", number: number), title: "Task \(number)",
                statusID: Status.defaults[number % 3].id, createdAt: start.addingTimeInterval(Double(number)),
                projectID: project?.id, description: String(repeating: "Some text. ", count: 20),
                priority: priorities[number % priorities.count],
                deadline: number % 4 == 0 ? nil : Day.december(1).adding(days: number % 60))
        }
        let entries = tasks.map { task in
            ActivityEntry(
                id: UUID(), time: task.createdAt, actor: .user, commandName: CreateTask.name, arguments: "{}",
                changes: [RecordChange(before: nil, after: .task(task))])
        }
        let relations = tasks.indices.dropLast().map { number in
            Relation(number.isMultiple(of: 2) ? .blocks : .related, from: tasks[number].id, to: tasks[number + 1].id)
        }
        return Status.defaults.map(TrackerRecord.status) + projects.map(TrackerRecord.project)
            + tasks.map(TrackerRecord.task) + entries.map(TrackerRecord.activityEntry)
            + relations.map(TrackerRecord.relation)
    }
}
