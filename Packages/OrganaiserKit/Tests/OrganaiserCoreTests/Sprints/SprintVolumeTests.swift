import Foundation
import OrganaiserCore
import Testing

/// Opening a sprint stays fast with 5,000 Tasks and 50,000 changes of them.
struct SprintVolumeTests {
    /// As in `ViewVolumeTests`: room for a busy Mac, and still far below a step that goes through the log per Task.
    private static let limit = Duration.seconds(1)

    @Test func theGraphOfASprintIsNotFarSlowerThanExpected() async throws {
        let bed = try await SprintBed.weekly(SetUpSprints(projectKey: "ORG", isOn: true, weeks: 8, startDay: .monday))
        try await bed.task("Task", sprint: "current")
        var records = try await bed.store.load()
        guard case .task(let first)? = records.first(where: { $0.id.kind == .task }) else { return }
        let tasks = (1...5_000).map { number in
            Task(
                id: UUID(), key: TaskKey(prefix: "ORG", number: number), title: "Task \(number)",
                statusID: first.statusID, createdAt: first.createdAt, projectID: first.projectID,
                description: String(repeating: "Some text. ", count: 20), sprintID: first.sprintID)
        }
        records = records.filter { $0.id.kind != .task } + tasks.map(TrackerRecord.task)
        for number in 0..<50_000 {
            var before = tasks[number % tasks.count]
            before.estimate = number % 7
            records.append(.activityEntry(ActivityEntry(
                id: UUID(), time: day(number % 50, hour: 12), actor: .user, commandName: UpdateTasks.name,
                arguments: "{}", changes: [RecordChange(before: .task(before), after: .task(tasks[number % 5_000]))])))
        }
        let commands = CommandLayer(
            store: InMemoryTrackerStore(records: records), clock: FixedWallClock(now: day(50, hour: 10)))
        _ = try await commands.execute(ListProjects(), as: .user)  // Loads the data.
        var fastest = Duration.seconds(1_000)
        for _ in 0..<5 where fastest >= Self.limit {
            let clock = ContinuousClock()
            let start = clock.now
            let report = try await commands.execute(GetSprint(projectKey: "ORG"), as: .user)
            fastest = min(fastest, start.duration(to: clock.now))
            #expect(report.numbers?.scope == 5_000)
            #expect(report.days.compactMap(\.numbers).count == 51)
        }
        print("Sprint graph of 5,000 Tasks and 50,000 changes: \(fastest)")
        #expect(fastest < Self.limit)
    }
}
