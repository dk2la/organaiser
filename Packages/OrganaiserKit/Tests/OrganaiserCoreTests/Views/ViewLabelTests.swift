import Foundation
import OrganaiserCore
import Testing

/// Filtering and grouping by label, the property of which a Task can have several values.
struct ViewLabelTests {
    private let bed = ViewTestbed()

    /// The shared labels “Bug” and “Idea”, “Design” in ORG and WORK, and Tasks named after their labels.
    private func fill() async throws {
        _ = try await bed.project("Organaiser", "ORG")
        _ = try await bed.project("Work", "WORK")
        for name in ["Bug", "Idea"] { try await bed.commands.label(name) }
        for key in ["ORG", "WORK"] { try await bed.commands.label("Design", in: key) }
        let tasks = [
            CreateTask(title: "Bug", labels: ["Bug"]), CreateTask(title: "Bug+Idea", labels: ["Bug", "Idea"]),
            CreateTask(title: "None"),
            CreateTask(title: "ORG Design+Bug", projectKey: "ORG", labels: ["Design", "Bug"]),
            CreateTask(title: "WORK Design", projectKey: "WORK", labels: ["Design"])
        ]
        for task in tasks {
            bed.clock.advance(by: 1)
            _ = try await bed.commands.execute(task, as: .user)
        }
    }

    // MARK: Filtering

    @Test func everyOperatorLooksAtAllLabelsOfATask() async throws {
        try await fill()

        #expect(try await bed.titles(where: TaskCondition(.label, .includesAny, ["bug"]))
            == ["Bug", "Bug+Idea", "ORG Design+Bug"])
        #expect(try await bed.titles(where: TaskCondition(.label, .includesAny, ["Idea", "Design"]))
            == ["Bug+Idea", "ORG Design+Bug", "WORK Design"])
        #expect(try await bed.titles(where: TaskCondition(.label, .includesAll, ["Bug", "Idea"])) == ["Bug+Idea"])
        #expect(try await bed.titles(where: TaskCondition(.label, .includesAll, ["Bug", "Design"]))
            == ["ORG Design+Bug"])
        #expect(try await bed.titles(where: TaskCondition(.label, .includesNone, ["Bug", "Idea"]))
            == ["None", "WORK Design"])
        #expect(try await bed.titles(where: TaskCondition(.label, .hasNone)) == ["None"])
        #expect(try await bed.titles(where: TaskCondition(.label, .hasAny)).count == 4)
    }

    @Test func anIDMeansTheLabelOfOneProject() async throws {
        try await fill()
        let design = try await bed.commands.execute(ListLabels(projectKey: "ORG"), as: .user)[1]

        #expect(try await bed.titles(where: TaskCondition(.label, .includesAny, [design.id.uuidString]))
            == ["ORG Design+Bug"])
    }

    @Test func anUnknownLabelOrAnUnfitOperatorIsRefusedButADeletedLabelIsNot() async throws {
        try await fill()
        let error = await #expect(throws: CommandError.self) {
            try await bed.titles(where: TaskCondition(.label, .includesAny, ["Chore"]))
        }
        #expect(error?.localizedDescription == "There is no Label “Chore”. Use one of: Bug, Design, Idea.")
        await #expect(throws: CommandError.self) {
            try await bed.titles(where: TaskCondition(.label, .isOneOf, ["Bug"]))
        }

        let gone = try await bed.commands.label("Gone")
        try await bed.commands.execute(DeleteLabel(label: "Gone"), as: .user)
        #expect(try await bed.titles(where: TaskCondition(.label, .includesAny, [gone.id.uuidString])).isEmpty)
    }

    // MARK: Grouping

    @Test func aTaskWithSeveralLabelsIsInTheGroupOfEachAndCountsOnce() async throws {
        try await fill()

        let view = try await bed.view(ViewQuery(grouping: .label))

        #expect(view.outline == [
            "Bug: Bug, Bug+Idea, ORG Design+Bug", "Design: ORG Design+Bug", "Design: WORK Design", "Idea: Bug+Idea",
            "No label: None"
        ])
        #expect(view.groups.map(\.count) == [3, 1, 1, 1, 1])
        #expect(view.count == 5)
        #expect(Set(view.groups.map(\.id)).count == 5)
        #expect(view.labels.map(\.name) == ["Bug", "Design", "Design", "Idea"])
        #expect(view.labels(of: view.groups[1].tasks[0]).map(\.name) == ["Bug", "Design"])
    }

    @Test func closedTasksThatDoNotShowCountInEachGroupToo() async throws {
        try await bed.commands.label("Bug")
        try await bed.commands.label("Idea")
        _ = try await bed.commands.execute(CreateTask(title: "Old", labels: ["Bug", "Idea"]), as: .user)
        _ = try await bed.commands.execute(MoveTask(task: "T-1", category: .completed), as: .user)

        let view = try await bed.view(ViewQuery(grouping: .label, closed: .hidden, showsEmptyGroups: true))

        #expect(view.outline == ["Bug: ", "Idea: ", "No label: "])
        #expect(view.groups.map(\.hiddenClosedCount) == [1, 1, 0])
        #expect(view.hiddenClosedCount == 1)
    }

    @Test func labelsWorkOnBothLevels() async throws {
        try await fill()

        let byProject = try await bed.view(ViewQuery(grouping: .project, subgrouping: .label))
        let byLabel = try await bed.view(ViewQuery(grouping: .label, subgrouping: .project))

        #expect(byProject.groups.map(\.count) == [1, 1, 3])
        #expect(byProject.groups[0].subgroups?.map(\.name) == ["Bug", "Design"])
        #expect(byLabel.groups[0].name == "Bug")
        #expect(byLabel.groups[0].subgroups?.map(\.name) == ["Organaiser", "No Project"])
    }

    @Test func emptyGroupsAreOnlyLeftOutWhenNoTaskCouldBeInThem() async throws {
        try await fill()
        func names(_ condition: TaskCondition) async throws -> [String] {
            let filter = TaskFilter(conditions: [condition, TaskCondition(.project, .isOneOf, ["ORG"])])
            return try await bed.view(ViewQuery(filter: filter, grouping: .label, showsEmptyGroups: true))
                .groups.map(\.name)
        }

        // A Task with the label Bug can have any other one.
        #expect(try await names(TaskCondition(.label, .includesAny, ["Bug"])) == ["Bug", "Design", "Idea"])
        #expect(try await names(TaskCondition(.label, .includesAll, ["Bug", "Idea"])) == ["Bug", "Design", "Idea"])
        #expect(try await names(TaskCondition(.label, .includesNone, ["Bug"])) == ["Design", "Idea", "No label"])
        #expect(try await names(TaskCondition(.label, .hasNone)) == ["No label"])
        #expect(try await names(TaskCondition(.label, .hasAny)) == ["Bug", "Design", "Idea"])
    }

    // MARK: Menus

    @Test func theMenusOfferTheLabelsTasksOfTheViewCanHave() async throws {
        try await fill()
        func info(_ base: TaskFilter?) async throws -> TaskPropertyInfo {
            try #require(try await bed.commands.execute(ListTaskProperties(within: base), as: .user)[.label])
        }

        let all = try await info(nil)
        #expect(all.options.map(\.name) == ["Bug", "Design", "Design", "Idea"])
        #expect(all.options.map(\.detail) == [nil, "Organaiser", "Work", nil])
        #expect(all.operators == [.includesAny, .includesAll, .includesNone, .hasNone, .hasAny])
        #expect(all.canBeUnset)
        let own = try await info(.project("ORG"))
        #expect(own.options.map(\.detail) == [nil, "Organaiser", nil])
        #expect(own.otherOptions.map(\.detail) == ["Work"])
        let bugs = try await info(TaskFilter(conditions: [TaskCondition(.label, .includesAny, ["Bug"])]))
        #expect(bugs.options.count == 4)
        #expect(!bugs.canBeUnset)
    }
}
