import Foundation
import OrganaiserCore
import Testing

/// Filtering and grouping by sprint.
struct ViewSprintTests {
    private let bed = ViewTestbed()

    /// ORG and WORK have sprints of a week, WORK from Wednesday; HOME has none.
    private func fill() async throws {
        for (name, key) in [("Organaiser", "ORG"), ("Work", "WORK"), ("Home", "HOME")] {
            _ = try await bed.project(name, key)
        }
        try await bed.commands.execute(
            SetUpSprints(projectKey: "ORG", isOn: true, weeks: 1, startDay: .monday), as: .user)
        try await bed.commands.execute(SetUpSprints(
            projectKey: "WORK", isOn: true, weeks: 1, startDay: .wednesday, upcomingSprints: 1), as: .user)
        for (title, project, sprint) in [
            ("Now", "ORG", "current"), ("Soon", "ORG", "next"), ("Any time", "ORG", nil), ("Report", "WORK", "next"),
            ("Paint", "HOME", nil)
        ] {
            bed.clock.advance(by: 1)
            try await bed.commands.execute(CreateTasks([NewTask(title: title, fields: TaskFields(
                projectKey: project, category: .unstarted, sprint: sprint))]), as: .user)
        }
    }

    private func titles(_ comparison: FilterOperator, _ values: String...) async throws -> [String] {
        try await bed.titles(where: TaskCondition(.sprint, comparison, values.isEmpty ? nil : values))
    }

    @Test func theCurrentSprintMovesOnWithTheTime() async throws {
        try await fill()
        #expect(try await titles(.isOneOf, "current") == ["Now"])
        #expect(try await titles(.isOneOf, "Next") == ["Soon", "Report"])
        #expect(try await titles(.isOneOf, "previous").isEmpty)
        #expect(try await titles(.isOneOf, "Sprint 1") == ["Now", "Report"])
        #expect(try await titles(.isNot, "current", "next") == ["Any time", "Paint"])
        #expect(try await titles(.hasNone) == ["Any time", "Paint"])

        bed.clock.advance(by: 8 * 24 * 3600)
        #expect(try await titles(.isOneOf, "current") == ["Now", "Soon", "Report"])
        #expect(try await titles(.isOneOf, "1") == ["Report"])
        await #expect(throws: CommandError.self) { try await titles(.isOneOf, "soon") }
    }

    @Test func aSavedViewKeepsTheRelativeSprintAndTheIdOfANamedOne() async throws {
        try await fill()
        func settings(_ value: String) -> ViewSettings {
            ViewSettings(query: ViewQuery(filter: TaskFilter(conditions: [
                TaskCondition(.project, .isOneOf, ["ORG"]), TaskCondition(.sprint, .isOneOf, [value])
            ])))
        }
        let view = try await bed.commands.execute(
            CreateSavedView(name: "Sprint", settings: settings("current")), as: .user)
        #expect(view.settings.query.filter?.conditions?[1].values == ["current"])
        let named = try await bed.commands.execute(
            CreateSavedView(name: "Second", settings: settings("Sprint 2")), as: .user)
        let ids = try #require(named.settings.query.filter?.conditions?[1].values)
        #expect(ids.allSatisfy { UUID(uuidString: $0) != nil })

        bed.clock.advance(by: 7 * 24 * 3600)
        func shown(_ view: SavedView) async throws -> [String] {
            try await bed.view(view.settings.query).groups.flatMap(\.tasks).map(\.title)
        }
        #expect(try await shown(view) == ["Now", "Soon"])
        // Without sprints it shows nothing, and works again with them.
        try await bed.commands.execute(SetUpSprints(projectKey: "ORG", isOn: false), as: .user)
        #expect(try await shown(view).isEmpty)
        #expect(try await shown(named).isEmpty)
    }

    @Test func tasksAreGroupedBySprint() async throws {
        try await fill()
        let all = try await bed.view(ViewQuery(grouping: .sprint))
        #expect(all.outline == [
            "Sprint 1: Now", "Sprint 2: Soon", "Sprint 1: Report", "No sprint: Any time, Paint"
        ])
        #expect(all.sprint(of: all.groups[0])?.phase == .current)
        #expect(all.sprint(of: all.groups[1].tasks[0])?.number == 2)

        bed.clock.advance(by: 7 * 24 * 3600)
        let board = try await bed.view(ViewQuery(filter: .project("ORG"), grouping: .sprint, showsEmptyGroups: true))
        // A sprint that is over shows only with Tasks.
        #expect(board.outline == ["Sprint 2: Now, Soon", "Sprint 3: ", "Sprint 4: ", "No sprint: Any time"])
    }

    @Test func projectsWithoutSprintsShowNoTraceOfThem() async throws {
        try await fill()
        func info(_ base: TaskFilter?) async throws -> TaskPropertyInfo {
            try #require(try await bed.commands.execute(ListTaskProperties(within: base), as: .user)[.sprint])
        }
        let own = try await info(.project("ORG"))
        #expect(own.isUsed)
        #expect(own.relativeOptions.map(\.name) == ["Current sprint", "Next sprint", "Previous sprint"])
        #expect(own.options.map(\.name) == ["Sprint 1", "Sprint 2", "Sprint 3"])
        #expect(try await info(nil).options.map(\.detail) == Array(repeating: "Organaiser", count: 3) + ["Work"])

        for base in [TaskFilter.project("HOME"), .project(nil)] {
            #expect(try await !info(base).isUsed)
            #expect(try await info(base).options.isEmpty)
            #expect(try await info(base).relativeOptions.isEmpty)
        }
        let home = try await bed.view(ViewQuery(filter: .project("HOME")))
        #expect(home.sprints == nil)
        #expect(!home.usesSprints)
        #expect(try await bed.commands.execute(GetTask(task: "HOME-1"), as: .user).sprintSettings == nil)
    }

    @MainActor
    @Test func theDisplayOptionsOfferSprintsOnlyWhereTheyAreUsed() async throws {
        try await fill()
        func groupings(_ project: String) async -> [String] {
            let model = ViewOptionsModel(commands: bed.commands, base: .project(project))
            await model.load()
            return model.groupings.map(\.name)
        }
        #expect(await groupings("ORG").contains("Sprint"))
        #expect(await !groupings("HOME").contains("Sprint"))
    }

    @Test func aNamedSprintOfOneProjectIsGroupedByItsStatuses() async throws {
        try await fill()
        let second = try #require(
            try await bed.commands.execute(ListSprints(projectKey: "ORG"), as: .user).sprints
                .first { $0.sprint.number == 2 }).sprint
        let one = try await bed.view(.board(.sprint(second.id.uuidString)))
        #expect(one.groups.allSatisfy { $0.property == .status })
        #expect(one.groups.flatMap(\.tasks).map(\.title) == ["Soon"])

        // Two Projects have a next sprint.
        #expect(try await bed.view(.board(.sprint("next"))).groups.allSatisfy { $0.property == .statusCategory })
    }
}
