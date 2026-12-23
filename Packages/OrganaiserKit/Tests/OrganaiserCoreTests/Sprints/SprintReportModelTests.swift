import OrganaiserCore
import Testing

/// The open sprint on the screen.
@MainActor
struct SprintReportModelTests {
    @Test func itFollowsTheDataAndKnowsTheSprintsBesideIt() async throws {
        let bed = try await SprintBed.weekly()
        try await bed.task("Build", sprint: "current")
        let project = try #require(try await bed.commands.execute(ListProjects(), as: .user).first)
        let model = SprintReportModel(
            commands: bed.commands, projectID: project.id, number: 1, pause: .milliseconds(20))
        let following = _Concurrency.Task { await model.follow() }
        try await wait { model.report?.numbers?.scope == 1 }
        #expect(model.previous == nil)
        #expect(model.next?.number == 2)

        for title in ["Test", "Ship"] { try await bed.task(title, sprint: "current") }
        try await wait { model.report?.numbers?.scope == 3 }
        try await bed.run(DeleteProject(projectKey: "ORG"))
        try await wait { model.report == nil }
        following.cancel()
    }

    private func wait(until isTrue: () -> Bool) async throws {
        for _ in 0..<500 where !isTrue() { try await _Concurrency.Task.sleep(for: .milliseconds(10)) }
        #expect(isTrue())
    }
}
