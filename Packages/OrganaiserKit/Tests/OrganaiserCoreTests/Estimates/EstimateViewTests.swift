import Foundation
import OrganaiserCore
import Testing

/// Filtering by estimate and what the menus of a view offer.
struct EstimateViewTests {
    private func info(_ bed: SubtaskBed, _ base: TaskFilter? = nil) async throws -> TaskPropertyInfo {
        try #require(try await bed.commands.execute(ListTaskProperties(within: base), as: .user)[.estimate])
    }

    /// ORG counts in Fibonacci, WORK in T-shirt sizes.
    private func tracker() async throws -> SubtaskBed {
        let bed = try await SubtaskBed()
        try await bed.useEstimates()
        try await bed.useEstimates("WORK", .tShirt)
        try await bed.task("Plan", estimate: 3)
        try await bed.task("Build", estimate: 8)
        try await bed.task("Report", in: "WORK", estimate: 3)
        try await bed.task("Rest", in: "WORK")
        return bed
    }

    @Test func tasksAreFilteredByPointsOrSize() async throws {
        let bed = try await tracker()

        #expect(try await bed.titles(where: TaskCondition(.estimate, .isOneOf, ["3"])) == ["Plan", "Report"])
        #expect(try await bed.titles(where: TaskCondition(.estimate, .isOneOf, ["m", "XL"]))
            == ["Plan", "Build", "Report"])
        #expect(try await bed.titles(where: TaskCondition(.estimate, .isNot, ["3"])) == ["Build", "Rest"])
        #expect(try await bed.titles(where: TaskCondition(.estimate, .hasNone)) == ["Rest"])
        #expect(try await bed.titles(where: TaskCondition(.estimate, .hasAny)) == ["Plan", "Build", "Report"])
        #expect(try await bed.titles(where: TaskCondition(.estimate, .isOneOf, ["99"])).isEmpty)
        #expect(await bed.message { _ = try await bed.titles(where: TaskCondition(.estimate, .isOneOf, ["huge"])) }
            == "There is no Estimate “huge”. Give points or a T-shirt size, e.g. 3 or M.")
    }

    @Test func aSavedFilterStillRunsAfterEstimatesAreSwitchedOffAndFindsNoHiddenValue() async throws {
        let bed = try await tracker()
        for key in ["ORG", "WORK"] {
            try await bed.settings(SetProjectSettings(projectKey: key, usesEstimates: false))
        }

        #expect(try await bed.titles(where: TaskCondition(.estimate, .isOneOf, ["3", "XL"])).isEmpty)
        #expect(try await bed.titles(where: TaskCondition(.estimate, .hasNone)).count == 4)
    }

    @Test func theMenuOffersTheValuesOfTheProjectsAndThoseTasksHave() async throws {
        let bed = try await tracker()

        #expect(try await info(bed, .project("ORG")).options.map(\.name) == ["1", "2", "3", "5", "8"])
        #expect(try await info(bed, .project("WORK")).options.map(\.name) == ["XS", "S", "M", "L", "XL"])
        let both = try await info(bed)
        #expect(both.options.map(\.name) == ["1", "2", "3", "5", "8"])
        #expect(both.options.map(\.detail) == ["XS", "S", "M", "L", "XL"])
        #expect(both.canBeUnset)
        try await bed.useEstimates("ORG", .linear)
        #expect(try await info(bed, .project("ORG")).options.map(\.name) == ["1", "2", "3", "4", "5", "8"])
    }

    @MainActor
    @Test func aViewWithoutEstimatesDoesNotMentionThem() async throws {
        let bed = try await tracker()
        try await bed.run(CreateProject(name: "Home", key: "HOME"))
        func model(_ projectKey: String) async -> ViewOptionsModel {
            let model = ViewOptionsModel(commands: bed.commands, base: .project(projectKey))
            await model.load()
            return model
        }
        func offers(_ model: ViewOptionsModel) -> [Bool] {
            let menu = FilterMenuModel(options: model)
            menu.open(.add)
            return [menu.entries.map(\.name), model.visibleProperties.map(\.name)].map { $0.contains("Estimate") }
        }

        #expect(offers(await model("ORG")) == [true, true])
        #expect(offers(await model("HOME")) == [false, false])
        #expect(offers(ViewOptionsModel(commands: bed.commands)) == [false, false])
        #expect(!(await model("ORG")).groupings.map(\.name).contains("Estimate"))
    }

    @MainActor
    @Test func aFilterOnAValueNoTaskCanHaveKeepsItsName() async throws {
        let bed = try await tracker()
        let filter = TaskFilter(conditions: [TaskCondition(.estimate, .isOneOf, ["64"])])
        let model = ViewOptionsModel(
            commands: bed.commands, base: .project("ORG"), settings: ViewSettings(query: ViewQuery(filter: filter)))
        await model.load()

        #expect(model.conditions.map(\.text) == ["Estimate is 64"])
    }
}
