import Foundation
import OrganaiserCore
import Testing

/// What estimates add up to: in groups, and in the progress of parents, epics and milestones.
struct EstimateSumTests {
    private func points(_ completed: Int, _ total: Int) -> TaskProgress {
        TaskProgress(completed: completed, total: total, isInPoints: true)
    }

    // MARK: Groups

    @Test func everyGroupHasTheSumOfItsEstimatesAndATaskWithoutOneCountsAsOne() async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates()
        try await bed.task("Plan", estimate: 5)
        try await bed.task("Build")
        try await bed.task("Ship", estimate: 3, category: .started)

        let view = try await bed.view(ViewQuery(grouping: .statusCategory, subgrouping: .priority))

        #expect(view.groups.map(\.points) == [6, 3])
        #expect(view.groups[0].subgroups?.map(\.points) == [6])
        #expect(view.points == 9)
        try await bed.settings(SetProjectSettings(projectKey: "ORG", countsUnestimated: false))
        #expect(try await bed.view(ViewQuery(grouping: .statusCategory)).groups.map(\.points) == [5, 3])
    }

    @Test func aGroupOfSeveralProjectsAddsThePointsAndCountsTasksOfProjectsWithoutEstimatesAsOne() async throws {
        let bed = try await SubtaskBed()
        try await bed.run(CreateProject(name: "Home", key: "HOME"))
        try await bed.useEstimates()
        try await bed.useEstimates("WORK", .tShirt)
        try await bed.settings(SetProjectSettings(projectKey: "WORK", countsUnestimated: false))
        try await bed.task("Plan", estimate: 5)
        try await bed.task("Report", in: "WORK", estimate: 3)
        try await bed.task("Unknown", in: "WORK")
        try await bed.task("Paint", in: "HOME")
        try await bed.task("Milk", in: nil)

        let view = try await bed.view(ViewQuery(grouping: .project))

        #expect(try await bed.view().groups.map(\.points) == [10])
        // Nothing to show where no Task can have an estimate.
        #expect(Dictionary(uniqueKeysWithValues: view.groups.map { ($0.name, $0.points) })
            == ["Org": 5, "Work": 3, "Home": nil, "No Project": nil])
    }

    @Test func aTaskInSeveralGroupsCountsOnceInTheView() async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates()
        try await bed.run(CreateLabel(name: "Bug", color: .red))
        try await bed.run(CreateLabel(name: "Idea", color: .gray))
        try await bed.create(NewTask(title: "Plan", fields: TaskFields(
            projectKey: "ORG", labels: ["Bug", "Idea"], estimate: 5)))

        let view = try await bed.view(ViewQuery(grouping: .label))

        #expect(view.groups.map(\.points) == [5, 5])
        #expect(view.points == 5)
    }

    @Test func aRowShowsTheNameTheProjectGivesTheEstimate() async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates()
        try await bed.useEstimates("WORK", .tShirt)
        try await bed.task("Plan", estimate: 3)
        try await bed.task("Report", in: "WORK", estimate: 3)
        try await bed.task("Milk", in: nil)

        let view = try await bed.view()
        let tasks = view.groups.flatMap(\.tasks)

        #expect(tasks.map { view.estimate(of: $0)?.name } == ["3", "M", nil])
        #expect(tasks.map { view.estimateSettings(for: $0) != nil } == [true, true, false])
    }

    // MARK: Progress

    @Test func progressOfAParentCountsPointsAndLeavesCanceledOnesOut() async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates()
        try await bed.task("Trip", estimate: 8)
        try await bed.task("Flights", estimate: 5, category: .completed, parent: "ORG-1")
        try await bed.task("Hotel", estimate: 2, parent: "ORG-1")
        try await bed.task("Visa", parent: "ORG-1")
        try await bed.task("Cruise", estimate: 8, category: .canceled, parent: "ORG-1")

        #expect(try await bed.details("ORG-1").progress == points(5, 8))
        let view = try await bed.view()
        #expect(view.progress(of: try await bed.details("ORG-1").task) == points(5, 8))
        try await bed.settings(SetProjectSettings(projectKey: "ORG", countsUnestimated: false))
        #expect(try await bed.details("ORG-1").progress == points(5, 7))
        try await bed.settings(SetProjectSettings(projectKey: "ORG", usesEstimates: false))
        #expect(try await bed.details("ORG-1").progress == TaskProgress(completed: 1, total: 3))
    }

    @Test func progressOfAnEpicAndItsMilestonesCountsPoints() async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates()
        _ = try await bed.commands.epic("Launch", milestones: ["Alpha"])
        try await bed.task("Plan", estimate: 3, category: .completed, epic: "Launch")
        try await bed.task("Build", estimate: 5, epic: "Launch")
        try await bed.update(TaskUpdate(task: "ORG-2", fields: TaskFields(milestone: "Alpha")))

        let launch = try await bed.commands.epicDetails("Launch")

        #expect(launch.progress == points(3, 8))
        #expect(launch.milestones.map(\.progress) == [points(0, 5)])
    }

    @Test func subtasksOfOtherProjectsCountAsOneNextToEstimates() async throws {
        let bed = try await SubtaskBed()
        try await bed.useEstimates()
        try await bed.task("Trip", in: "WORK")
        try await bed.task("Flights", estimate: 5, parent: "WORK-1")
        try await bed.task("Hotel", in: "WORK", category: .completed, parent: "WORK-1")

        #expect(try await bed.details("WORK-1").progress == points(1, 6))
        // Without the estimated one there are only Tasks to count.
        try await bed.run(DeleteTask(task: "ORG-1"))
        #expect(try await bed.details("WORK-1").progress == TaskProgress(completed: 1, total: 1))
    }

    @Test func progressCountsTasksWhileThereAreNoPoints() async throws {
        let bed = try await SubtaskBed()
        try await bed.settings(SetProjectSettings(
            projectKey: "ORG", usesEstimates: true, allowsZeroEstimates: true, countsUnestimated: false))
        try await bed.task("Trip")
        try await bed.task("Flights", category: .completed, parent: "ORG-1")
        try await bed.task("Hotel", estimate: 0, parent: "ORG-1")

        #expect(try await bed.details("ORG-1").progress == TaskProgress(completed: 1, total: 2))
        #expect(try await bed.view(ViewQuery(closed: .all)).points == 0)
    }
}
