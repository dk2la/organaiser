import Foundation
import OrganaiserCore
import Testing

/// How a view arranges its Tasks: layout, grouping, order, closed Tasks and the properties shown.
@MainActor
struct DisplayOptionsTests {
    private let bed = ViewTestbed()

    private func model(_ settings: ViewSettings = ViewSettings()) -> ViewOptionsModel {
        ViewOptionsModel(commands: bed.commands, settings: settings)
    }

    private func selected<Value>(_ options: [DisplayOption<Value>]) -> [String] {
        options.filter(\.isSelected).map(\.name)
    }

    private func option<Value>(_ name: String, _ options: [DisplayOption<Value>]) throws -> DisplayOption<Value> {
        try #require(options.first { $0.name == name })
    }

    @Test func aNewViewShowsItsDefaults() {
        let model = model()

        #expect(model.layout == .list)
        #expect(model.groupings.map(\.name).starts(with: [
            "None", "Project", "Status", "Status category", "Priority", "Label", "Epic", "Milestone",
            "Deadline", "Planned date"
        ]))
        #expect(!model.groupings.map(\.name).contains("Text"))
        #expect(selected(model.groupings) == ["None"])
        #expect(model.subgroupings.isEmpty)
        #expect(selected(model.orderings) == ["Manual"])
        #expect(selected(model.closedTasks) == ["Past week"])
        #expect(!model.showsEmptyGroups)
        #expect(selected(model.visibleProperties)
            == ["Task key", "Status", "Priority", "Label", "Epic", "Milestone", "Deadline", "Planned date", "Agent",
                "Blocked", "Subtasks"])
    }

    @Test func theOptionsDecideWhatTheViewShows() async throws {
        try await bed.task("Low", priority: .low)
        try await bed.task("Urgent today", priority: .urgent, deadline: .december(14))
        try await bed.task("Urgent", priority: .urgent, category: .completed)
        let model = model()

        model.select(grouping: try option("Priority", model.groupings))
        #expect(try await bed.view(model.query).outline == ["Urgent: Urgent today, Urgent", "Low: Low"])

        model.setShowsEmptyGroups(true)
        model.select(closedTasks: try option("None", model.closedTasks))
        #expect(try await bed.view(model.query).outline
            == ["Urgent: Urgent today", "High: ", "Medium: ", "Low: Low", "No priority: "])

        model.select(grouping: try option("None", model.groupings))
        model.select(ordering: try option("Priority", model.orderings))
        #expect(try await bed.view(model.query).outline == [": Urgent today, Low"])
    }

    @Test func aBoardAlwaysHasColumnsAndCanHaveRows() async throws {
        try await bed.task("Low", priority: .low)
        let model = model()
        model.setLayout(.board)
        #expect(!model.groupings.map(\.name).contains("None"))
        #expect(selected(model.groupings) == ["Status"])
        #expect(model.showsEmptyGroups)
        #expect(model.subgroupings.map(\.name)
            .starts(with: ["None", "Project", "Priority", "Label", "Epic", "Milestone", "Deadline", "Planned date"]))

        model.select(subgrouping: try option("Priority", model.subgroupings))
        model.setShowsEmptyGroups(false)

        let board = try await bed.view(model.query)
        #expect(board.groups.map(\.name) == ["Backlog"])
        #expect(board.groups.first?.subgroups?.map(\.name) == ["Low"])

        // The rows stay when the view becomes a list.
        model.setLayout(.list)
        #expect(selected(model.groupings) == ["Status"])
        #expect(selected(model.subgroupings) == ["Priority"])
    }

    @Test func theSecondGroupingNeverRepeatsTheFirst() throws {
        let model = model(ViewSettings(query: ViewQuery(grouping: .priority, subgrouping: .statusCategory)))

        model.select(grouping: try option("Status", model.groupings))
        #expect(selected(model.subgroupings) == ["None"])

        model.select(subgrouping: try option("Project", model.subgroupings))
        model.select(grouping: try option("Priority", model.groupings))
        #expect(selected(model.subgroupings) == ["Project"])
        model.select(grouping: try option("None", model.groupings))
        #expect(model.settings == ViewSettings())
    }

    @Test func goingBackToTheDefaultsLeavesNoTrace() throws {
        let model = model()
        model.select(ordering: try option("Created", model.orderings))
        model.select(closedTasks: try option("All", model.closedTasks))
        model.setShowsEmptyGroups(true)
        model.toggle(.taskKey)
        model.setLayout(.board)
        #expect(!selected(model.visibleProperties).contains("Task key"))
        #expect(model.settings != ViewSettings())

        model.setLayout(.list)
        model.select(ordering: try option("Manual", model.orderings))
        model.select(closedTasks: try option("Past week", model.closedTasks))
        model.setShowsEmptyGroups(false)
        model.toggle(.taskKey)

        #expect(model.settings == ViewSettings())
    }

    @Test func choicesFromALaterVersionAreShownAndKept() throws {
        let json = #"{"layout":"timeline","query":{"grouping":"mood","ordering":"smell"}}"#
        let settings = try JSONDecoder().decode(ViewSettings.self, from: Data(json.utf8))
        let model = model(settings)

        #expect(model.layout == .list)
        #expect(selected(model.groupings) == ["mood"])
        #expect(selected(model.orderings) == ["smell"])
        model.setShowsEmptyGroups(true)

        #expect(model.settings.query.grouping == settings.query.grouping)
        #expect(model.settings.layout == settings.layout)
    }
}
