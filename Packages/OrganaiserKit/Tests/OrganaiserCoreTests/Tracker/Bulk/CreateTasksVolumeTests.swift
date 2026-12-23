import Foundation
import OrganaiserCore
import Testing

/// An Agent that creates many Tasks at once does not wait long, also when there are 5,000 already.
struct CreateTasksVolumeTests {
    @Test(arguments: [TaskFields(category: .started, priority: .high), TaskFields(agent: "Codex")])
    func creatingFiveHundredTasksAmongFiveThousandIsFast(fields: TaskFields) async throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let old = (1...5_000).map { number in
            Task(
                id: UUID(), key: TaskKey(prefix: "T", number: number), title: "Task \(number)",
                statusID: Status.backlog.id, createdAt: start.addingTimeInterval(Double(number)))
        }
        let commands = makeCommandLayer(store: InMemoryTrackerStore(records: old.map { .task($0) }))
        _ = try await commands.execute(ListProjects(), as: .user)  // Loads the data.

        // Takes about 0.2 seconds in a debug build; working out the place of every Task for each new one takes 16.
        var fastest = Duration.seconds(1_000)
        for _ in 0..<3 where fastest >= .seconds(1) {
            let new = (0..<500).map { NewTask(title: "New \($0)", fields: fields) }
            let time = try await ContinuousClock().measure {
                _ = try await commands.execute(CreateTasks(new), as: .agent(name: "Claude"))
            }
            fastest = min(fastest, time)
        }
        print("volume: 500 new Tasks \(fastest)")
        #expect(fastest < .seconds(1))
    }
}
