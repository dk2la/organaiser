import Foundation
import OrganaiserCore
import Testing

/// Filtering and grouping by epic and milestone.
struct ViewEpicTests {
    private let bed = ViewTestbed()

    /// The epics of `CommandLayer.withEpics` and a Task in each place, named after it; "Plan" is in none.
    private func fill() async throws {
        _ = try await CommandLayer.withEpics(bed.commands)
        let tasks = [
            ("Launch Alpha", TaskFields(projectKey: "ORG", epic: "Launch", milestone: "Alpha")),
            ("Launch", TaskFields(projectKey: "ORG", epic: "Launch")),
            ("Polish Beta", TaskFields(projectKey: "ORG", epic: "Polish", milestone: "Beta")),
            ("Report", TaskFields(projectKey: "WORK", epic: "Report"))
        ]
        for (title, fields) in tasks {
            bed.clock.advance(by: 1)
            _ = try await bed.commands.execute(CreateTasks([NewTask(title: title, fields: fields)]), as: .user)
        }
    }

    @Test func tasksAreFilteredByEpicAndMilestoneByNameOrID() async throws {
        try await fill()
        let polish = try await bed.commands.epicDetails("Polish")

        #expect(try await bed.titles(where: TaskCondition(.epic, .isOneOf, ["launch"])) == ["Launch Alpha", "Launch"])
        #expect(try await bed.titles(where: TaskCondition(.epic, .isOneOf, [polish.id.uuidString])) == ["Polish Beta"])
        #expect(try await bed.titles(where: TaskCondition(.epic, .isNot, ["Launch", "Report"]))
            == ["Plan", "Polish Beta"])
        #expect(try await bed.titles(where: TaskCondition(.epic, .hasNone)) == ["Plan"])
        // The name means that milestone in every epic, the id one of them.
        #expect(try await bed.titles(where: TaskCondition(.milestone, .isOneOf, ["Beta", "Alpha"]))
            == ["Launch Alpha", "Polish Beta"])
        #expect(try await bed.titles(
            where: TaskCondition(.milestone, .isOneOf, [polish.milestones[0].id.uuidString])) == ["Polish Beta"])
        #expect(try await bed.titles(
            where: TaskCondition(.epic, .isOneOf, ["Launch"]), TaskCondition(.milestone, .hasNone)) == ["Launch"])
        #expect(await message { try await bed.titles(where: TaskCondition(.epic, .isOneOf, ["Lunch"])) }
            == "There is no Epic “Lunch”. Use one of: Launch, Polish, Report.")
    }

    @Test func tasksAreGroupedInTheUsersOrderOfEpicsAndMilestones() async throws {
        try await fill()
        _ = try await bed.commands.execute(MoveEpic(epic: "Polish", position: 0), as: .user)

        let byEpic = try await bed.view(ViewQuery(grouping: .epic))
        let byBoth = try await bed.view(ViewQuery(filter: .project("ORG"), grouping: .epic, subgrouping: .milestone))

        #expect(byEpic.outline == [
            "Polish: Polish Beta", "Launch: Launch Alpha, Launch", "Report: Report", "No epic: Plan"
        ])
        #expect(byBoth.groups.map { $0.subgroups?.map(\.name) }
            == [["Beta"], ["Alpha", "No milestone"], ["No milestone"]])
        #expect(byEpic.epics.map(\.name) == ["Polish", "Launch", "Report"])
        #expect(byEpic.milestones.map(\.name) == ["Beta", "Final", "Alpha", "Beta", "Draft"])
        let task = byEpic.groups[0].tasks[0]
        #expect(byEpic.epic(of: task)?.name == "Polish")
        #expect(byEpic.milestone(of: task)?.name == "Beta")
        #expect(byBoth.epics.map(\.name) == ["Polish", "Launch"])
    }

    @Test func emptyGroupsAreThoseATaskOfTheViewCouldBeInAndNoClosedEpics() async throws {
        try await fill()
        _ = try await bed.commands.epic("Old", state: .completed)
        func names(_ grouping: TaskProperty, _ conditions: TaskCondition...) async throws -> [String] {
            let filter = TaskFilter(conditions: conditions + [TaskCondition(.project, .isOneOf, ["ORG"])])
            return try await bed.view(ViewQuery(filter: filter, grouping: grouping, showsEmptyGroups: true))
                .groups.map(\.name)
        }

        #expect(try await names(.epic) == ["Launch", "Polish", "No epic"])
        #expect(try await names(.epic, TaskCondition(.epic, .isOneOf, ["Polish"])) == ["Polish"])
        #expect(try await names(.milestone, TaskCondition(.epic, .isOneOf, ["Polish"]))
            == ["Beta", "Final", "No milestone"])
        try await bed.commands.update("ORG-1", TaskFields(epic: "Old"))
        #expect(try await names(.epic) == ["Launch", "Polish", "Old", "No epic"])
    }

    @Test func theMenusOfferTheEpicsTasksOfTheViewCanHave() async throws {
        try await fill()
        func info(_ property: TaskProperty, _ base: TaskFilter?) async throws -> TaskPropertyInfo {
            try #require(try await bed.commands.execute(ListTaskProperties(within: base), as: .user)[property])
        }

        #expect(try await info(.epic, nil).options.map(\.detail) == ["Organaiser", "Organaiser", "Work"])
        let own = try await info(.epic, .project("ORG"))
        #expect(own.options.map(\.name) == ["Launch", "Polish"])
        #expect(own.options.allSatisfy { $0.detail == nil })
        #expect(own.otherOptions.map(\.name) == ["Report"])
        #expect(own.canBeUnset)
        #expect(try await info(.milestone, .project("ORG")).options.map(\.detail)
            == ["Launch", "Launch", "Polish", "Polish"])
        #expect(try await info(.epic, .project(nil)).options.isEmpty)
    }

    /// The Tasks of one epic are of one Project, so its Statuses are the groups.
    @Test func theProjectOfTheEpicDecidesWhichStatusesTheGroupsAre() async throws {
        try await fill()
        _ = try await bed.commands.execute(
            CreateStatus(name: "In Review", category: .started, projectKey: "ORG"), as: .user)
        func board(_ conditions: TaskCondition..., match: TaskFilter.Match = .all) async throws -> ViewResult {
            try await bed.view(.board(TaskFilter(match: match, conditions: conditions)))
        }
        let own = ["Backlog", "To Do", "In Progress", "In Review", "Done", "Canceled"]

        let epic = try await board(TaskCondition(.epic, .isOneOf, ["Launch"]))
        #expect(epic.groups.map(\.name) == own)
        #expect(epic.statuses.count == own.count)
        #expect(try await board(TaskCondition(.milestone, .isOneOf, ["Final"])).groups.map(\.name) == own)
        #expect(try await board(TaskCondition(.epic, .isOneOf, ["Launch", "Polish"])).groups.map(\.name) == own)
        // Tasks from several Projects, or from who knows where.
        for several in [
            try await board(TaskCondition(.epic, .isOneOf, ["Launch", "Report"])),
            try await board(TaskCondition(.epic, .isNot, ["Report"])),
            try await board(
                TaskCondition(.epic, .isOneOf, ["Launch"]), TaskCondition(.priority, .isOneOf, ["high"]), match: .any)
        ] {
            #expect(several.groups.allSatisfy { $0.property == .statusCategory })
        }
        // The epic is gone: nothing says which Project it was in.
        let gone = try await board(TaskCondition(.epic, .isOneOf, [UUID().uuidString]))
        #expect(gone.groups.count == 5)
        #expect(gone.groups.allSatisfy { $0.tasks.isEmpty })
    }
}
