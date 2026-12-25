import Foundation
import OrganaiserCore
import Testing

/// What the menus of a view offer to filter by.
struct TaskPropertyListTests {
    private func tracker() async throws -> ViewTestbed {
        let bed = ViewTestbed()
        _ = try await bed.project("Organaiser", "ORG")
        _ = try await bed.project("Work", "WORK")
        return bed
    }

    private func info(
        _ property: TaskProperty, in bed: ViewTestbed, within base: TaskFilter? = nil
    ) async throws -> TaskPropertyInfo {
        try #require(try await bed.commands.execute(ListTaskProperties(within: base), as: .user)[property])
    }

    @Test func everyPropertyIsListedWithItsOperators() async throws {
        let list = try await tracker().commands.execute(ListTaskProperties(), as: .user)

        #expect(list.properties.map(\.property) == TaskProperty.allCases)
        #expect(list.today == .december(14))
        #expect(list[.priority]?.operators == [.isOneOf, .isNot, .hasNone, .hasAny])
        #expect(list[.status]?.operators == [.isOneOf, .isNot])
        #expect(list[.created]?.operators == [.isOneOf, .isNot, .before, .after])
        #expect(list[.text]?.operators == [.includesAny, .includesAll, .includesNone])
    }

    @Test func valuesHaveNamesAndIcons() async throws {
        let bed = try await tracker()

        let priority = try await info(.priority, in: bed)
        #expect(priority.options.map(\.name) == ["Urgent", "High", "Medium", "Low"])
        #expect(priority.options.first?.icon == .priority(.urgent))
        #expect(try await info(.project, in: bed).options.map(\.name) == ["Organaiser", "Work"])
        #expect(try await info(.deadline, in: bed).options.prefix(4).map(\.name)
            == ["Today", "Yesterday", "Tomorrow", "This week"])
    }

    @Test func statusesOfSeveralProjectsSayWhichProjectTheyBelongTo() async throws {
        let bed = try await tracker()

        let all = try await info(.status, in: bed).options
        let own = try await info(.status, in: bed, within: .project("ORG")).options

        #expect(all.filter { $0.name == "Backlog" }.map(\.detail) == ["No Project", "Organaiser", "Work"])
        #expect(own.map(\.name) == ["Backlog", "To Do", "In Progress", "Done", "Canceled"])
        #expect(own.allSatisfy { $0.detail == nil })
        #expect(own.first?.icon == .status(.backlog))
    }

    @Test func onlyValuesThatTasksOfTheViewCanHaveAreOffered() async throws {
        let bed = try await tracker()
        let open = TaskFilter(conditions: [TaskCondition(.statusCategory, .isOneOf, ["backlog", "started"])])

        let project = try await info(.project, in: bed, within: .project("ORG"))
        #expect(project.options.map(\.name) == ["Organaiser"])
        #expect(!project.canBeUnset)
        #expect(project.otherOptions.map(\.name) == ["Work"])
        #expect(try await info(.statusCategory, in: bed, within: open).options.map(\.name) == ["Backlog", "Started"])
        #expect(Set(try await info(.status, in: bed, within: open).options.map(\.name)) == ["Backlog", "In Progress"])
    }

    @Test func aProjectInTrashIsNotOfferedButStillHasItsName() async throws {
        let bed = try await tracker()
        _ = try await bed.commands.execute(DeleteProject(projectKey: "WORK"), as: .user)

        let project = try await info(.project, in: bed)

        #expect(project.options.map(\.name) == ["Organaiser"])
        #expect(project.otherOptions.map(\.name) == ["Work"])
        #expect(project.otherOptions.first?.detail == "In Trash")
        #expect(try await info(.status, in: bed).otherOptions.contains { $0.detail == "Work" })
    }
}

/// How the settings of a view and what it starts with become one query.
struct ViewSettingsQueryTests {
    private let urgent = TaskCondition(.priority, .isOneOf, ["urgent"])
    private let dueToday = TaskCondition(.deadline, .isOneOf, ["today"])

    @Test func aTaskHasToPassWhatTheViewStartsWithAndTheUsersFilter() async throws {
        let bed = ViewTestbed()
        _ = try await bed.project("Organaiser", "ORG")
        try await bed.task("Urgent", in: "ORG", priority: .urgent)
        try await bed.task("Due", in: "ORG", deadline: .december(14))
        try await bed.task("Neither", in: "ORG")
        try await bed.task("Elsewhere", priority: .urgent)
        let settings = ViewSettings(query: ViewQuery(filter: TaskFilter(match: .any, conditions: [urgent, dueToday])))

        let result = try await bed.view(settings.query(within: .project("ORG")))

        #expect(result.groups.flatMap(\.tasks).map(\.title) == ["Urgent", "Due"])
    }

    @Test func filtersThatMatchAllAreJoinedWithoutGroups() {
        let settings = ViewSettings(query: ViewQuery(filter: TaskFilter(conditions: [urgent, dueToday])))

        let filter = settings.query(within: .project("ORG")).filter

        #expect(filter == TaskFilter(conditions: [TaskCondition(.project, .isOneOf, ["ORG"]), urgent, dueToday]))
        #expect(settings.query().filter == settings.query.filter)
    }

    @Test func aBoardIsGroupedByStatusAndShowsEmptyColumnsUnlessTheUserChose() {
        #expect(ViewSettings(layout: .board).query() == .board())
        #expect(ViewSettings(layout: .list).query() == ViewQuery(showsEmptyGroups: false))
        let own = ViewQuery(grouping: .priority, showsEmptyGroups: false)
        #expect(ViewSettings(query: own, layout: .board).query() == own)
    }
}
