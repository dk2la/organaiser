import Foundation
@testable import OrganaiserCore
import Testing

/// Moving through a view stays fast with 5,000 Tasks.
@MainActor
struct TrackerVolumeTests {
    @Test func theKeysAndTheFilterMenuAreFastWithFiveThousandTasks() async throws {
        let screen = TaskActionsTestbed()
        let priorities = [nil] + Priority.allCases.map(Optional.some)
        for start in stride(from: 0, to: 5_000, by: 500) {
            let tasks = (start..<start + 500).map {
                NewTask(title: "Task \($0)", fields: TaskFields(
                    category: StatusCategory.allCases[$0 % 3], priority: priorities[$0 % priorities.count]))
            }
            _ = try await screen.bed.commands.execute(CreateTasks(tasks), as: .user)
        }
        await screen.open(.withoutProject, as: .board)
        let options = screen.tracker.options
        options.select(subgrouping: try #require(options.subgroupings.first { $0.name == "Priority" }))
        await screen.tracker.refresh()
        screen.actions.update()
        await screen.press(.us(.downArrow))

        // One key takes about 0.004 seconds in a debug build; comparing the Tasks with each other takes seconds.
        try await expect(.milliseconds(300), "a key") {
            _ = screen.actions.press(.us(.downArrow), at: 0)
        }
        try await expect(.milliseconds(300), "the pointer") {
            let group = screen.actions.selection.groups[7]
            screen.actions.point(at: .init(group: group.id, task: group.tasks.randomElement() ?? UUID()))
        }
        try await expect(.seconds(1), "names for the filter bar") { await options.load() }
    }

    private func expect(_ limit: Duration, _ what: String, _ run: () async -> Void) async throws {
        var fastest = Duration.seconds(1_000)
        for _ in 0..<5 {
            fastest = min(fastest, await ContinuousClock().measure { await run() })
        }
        print("volume: \(what) \(fastest)")
        #expect(fastest < limit, "\(what): \(fastest)")
    }
}
