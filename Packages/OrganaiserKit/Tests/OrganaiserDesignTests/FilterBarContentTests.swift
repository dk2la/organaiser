import Foundation
import OrganaiserCore
@testable import OrganaiserDesign
import Testing

/// A filter as sentences in the filter bar.
@MainActor
struct FilterBarContentTests {
    private func options(_ filter: TaskFilter?) async -> ViewOptionsModel {
        let commands = CommandLayer(store: InMemoryTrackerStore(), clock: SystemWallClock())
        let options = ViewOptionsModel(commands: commands, settings: ViewSettings(query: ViewQuery(filter: filter)))
        await options.load()
        return options
    }

    @Test func aConditionReadsAsASentenceInParts() async throws {
        let content = FilterBarContent(await options(TaskFilter(conditions: [
            TaskCondition(.priority, .isOneOf, ["urgent", "high", "low"])
        ])))

        let chip = try #require(content.chips.first)
        #expect(chip.property == "Priority")
        #expect(chip.operator == "is any of")
        #expect(chip.values.map(\.text) == ["Urgent,", "High", "+1"])
        #expect(chip.values.first?.icon == .priority(.urgent))
        #expect(chip.spoken == "Priority is any of Urgent, High, Low")
        #expect(content.match == nil)
    }

    @Test func aValueDoesNotRepeatTheIconOfItsProperty() async throws {
        let content = FilterBarContent(await options(TaskFilter(conditions: [
            TaskCondition(.deadline, .before, ["tomorrow"])
        ])))
        #expect(content.chips.first?.values.map(\.icon) == [nil])
    }

    @Test func severalConditionsSayHowTheyAreMatched() async {
        let filter = TaskFilter(match: .any, conditions: [
            TaskCondition(.priority, .isOneOf, ["high"]), TaskCondition(.deadline, .hasNone)
        ])
        #expect(FilterBarContent(await options(filter)).match == "Match any filter")
    }

    @Test func aConditionBeingAddedStaysOutUntilItHasAValue() async {
        let options = await options(nil)
        let menu = FilterMenuModel(options: options)
        menu.open(.add)
        await menu.type("priority")
        menu.chooseHighlighted()
        #expect(FilterBarContent(options, hidden: menu.newCondition).isEmpty)

        menu.chooseHighlighted()
        #expect(FilterBarContent(options, hidden: menu.newCondition).chips.count == 1)
    }

    @Test func withoutAFilterThereIsNothingToShow() async {
        #expect(FilterBarContent(await options(nil)).isEmpty)
    }
}
