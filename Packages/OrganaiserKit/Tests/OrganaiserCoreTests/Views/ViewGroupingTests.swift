import Foundation
import OrganaiserCore
import Testing

/// How a view groups its Tasks, with counts, on one level or two.
struct ViewGroupingTests {
    @Test func withoutAGroupingThereIsOneGroup() async throws {
        let bed = ViewTestbed()
        try await bed.task("Buy milk")

        let view = try await bed.view()

        #expect(view.groups.count == 1)
        #expect(view.groups[0].property == nil)
        #expect(view.groups[0].count == 1)
        #expect(view.count == 1)
    }

    @Test func groupsHaveTheirValueNameAndCount() async throws {
        let bed = ViewTestbed()
        try await bed.task("A", priority: .low)
        try await bed.task("B")
        try await bed.task("C", priority: .urgent)
        try await bed.task("D", priority: .low)

        let view = try await bed.view(ViewQuery(grouping: .priority))

        #expect(view.outline == ["Urgent: C", "Low: A, D", "No priority: B"])
        #expect(view.groups.map(\.count) == [1, 2, 1])
        #expect(view.groups.map(\.value) == ["urgent", "low", nil])
        #expect(view.groups.allSatisfy { $0.property == .priority })
        #expect(view.count == 4)
    }

    @Test func emptyGroupsAreShownWhenAskedFor() async throws {
        let bed = ViewTestbed()
        try await bed.task("A", priority: .low)

        let view = try await bed.view(ViewQuery(grouping: .priority, showsEmptyGroups: true))

        #expect(view.outline == ["Urgent: ", "High: ", "Medium: ", "Low: A", "No priority: "])
    }

    @Test func emptyGroupsThatTheFilterRulesOutAreNotShown() async throws {
        let bed = ViewTestbed()
        _ = try await bed.project("Organaiser", "ORG")
        let filter = TaskFilter(conditions: [
            TaskCondition(.priority, .isOneOf, ["urgent", "high"]), TaskCondition(.statusCategory, .isNot, ["canceled"])
        ])

        let byPriority = try await bed.view(ViewQuery(filter: filter, grouping: .priority, showsEmptyGroups: true))
        let byStatus = try await bed.view(ViewQuery(filter: filter, grouping: .status, showsEmptyGroups: true))

        let overdue = TaskFilter(conditions: [TaskCondition(.deadline, .before, ["today"])])
        let byDeadline = try await bed.view(ViewQuery(filter: overdue, grouping: .deadline, showsEmptyGroups: true))

        #expect(byDeadline.groups.isEmpty)
        #expect(byPriority.groups.map(\.name) == ["Urgent", "High"])
        #expect(byStatus.groups.map(\.name) == ["Backlog", "Unstarted", "Started", "Completed"])
    }

    @Test func aSecondLevelDividesEachGroup() async throws {
        let bed = ViewTestbed()
        _ = try await bed.project("Organaiser", "ORG")
        try await bed.task("A", in: "ORG", priority: .high)
        try await bed.task("B", in: "ORG")
        try await bed.task("C", priority: .high)

        let view = try await bed.view(ViewQuery(grouping: .project, subgrouping: .priority))

        #expect(view.groups.map(\.name) == ["Organaiser", "No Project"])
        #expect(view.groups.map(\.count) == [2, 1])
        // The Tasks are in the second level only.
        #expect(view.groups.allSatisfy { $0.tasks.isEmpty })
        #expect(view.groups[0].subgroups?.map(\.name) == ["High", "No priority"])
        #expect(view.groups[0].subgroups?.map(\.count) == [1, 1])
        #expect(view.groups[1].subgroups?.map { $0.tasks.map(\.title) } == [["C"]])
        #expect(view.groups[0].allTasks.map(\.title) == ["A", "B"])
    }

    @Test func daysAreGroupedInOrder() async throws {
        let bed = ViewTestbed()
        try await bed.task("Later", deadline: .december(20))
        try await bed.task("Never")
        try await bed.task("Soon", deadline: .december(15))

        let view = try await bed.view(ViewQuery(grouping: .deadline))

        #expect(view.groups.map(\.value) == ["2026-12-15", "2026-12-20", nil])
        #expect(view.groups.last?.name == "No Deadline")
    }

    @Test func tasksOfOneSetAreGroupedByTheirStatus() async throws {
        let bed = ViewTestbed()
        _ = try await bed.project("Organaiser", "ORG")
        _ = try await bed.commands.execute(
            CreateStatus(name: "Review", category: .started, projectKey: "ORG"), as: .user)
        try await bed.task("Sketch", in: "ORG")
        // A nested condition that leaves one Project counts too.
        let filter = TaskFilter(groups: [
            TaskFilter(match: .any, conditions: [TaskCondition(.project, .isOneOf, ["ORG"])])
        ])

        let view = try await bed.view(ViewQuery(filter: filter, grouping: .status, showsEmptyGroups: true))

        #expect(view.outline == [
            "Backlog: Sketch", "To Do: ", "In Progress: ", "Review: ", "Done: ", "Canceled: "
        ])
        #expect(view.groups.allSatisfy { $0.property == .status })
        #expect(view.status(of: view.groups[3])?.name == "Review")
        #expect(view.category(of: view.groups[3]) == .started)
    }

    @Test func tasksOfSeveralSetsAreGroupedByStatusCategory() async throws {
        let bed = ViewTestbed()
        _ = try await bed.project("Organaiser", "ORG")
        try await bed.task("Sketch", in: "ORG", category: .started)
        try await bed.task("Buy milk")

        let view = try await bed.view(ViewQuery(grouping: .status))

        #expect(view.outline == ["Backlog: Buy milk", "Started: Sketch"])
        #expect(view.groups.allSatisfy { $0.property == .statusCategory })
        #expect(view.groups.map(view.category(of:)) == [.backlog, .started])
    }

    @Test func anUnknownOrUnfitGroupingIsRefused() async throws {
        let bed = ViewTestbed()

        await #expect(throws: CommandError.validation(field: "grouping", message: """
            Tasks cannot be grouped by “text”. Use one of: project, status, statusCategory, priority, label, \
            epic, milestone, sprint, deadline, plannedDate, agent, parent, today.
            """)) {
            try await bed.view(ViewQuery(grouping: .text))
        }
        await #expect(throws: CommandError.validation(
            field: "subgrouping", message: "A second grouping needs a first one: give grouping too.")) {
            try await bed.view(ViewQuery(subgrouping: .priority))
        }
    }
}
