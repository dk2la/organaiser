import Foundation
import OrganaiserCore
import Testing

/// The filter menu at the parts of the filter bar, and its days and words.
@MainActor
struct FilterMenuPartsTests {
    private let bed = ViewTestbed()

    private func open(
        _ conditions: [TaskCondition] = [], base: TaskFilter? = nil
    ) async -> (ViewOptionsModel, FilterMenuModel) {
        let filter = conditions.isEmpty ? nil : TaskFilter(conditions: conditions)
        let options = ViewOptionsModel(
            commands: bed.commands, base: base, settings: ViewSettings(query: ViewQuery(filter: filter)))
        await options.load()
        return (options, FilterMenuModel(options: options))
    }

    private func names(_ menu: FilterMenuModel) -> [String] { menu.entries.map(\.name) }
    private func selected(_ menu: FilterMenuModel) -> [String] { menu.entries.filter(\.isSelected).map(\.name) }
    private func highlighted(_ menu: FilterMenuModel) -> String? {
        menu.entries.first { $0.id == menu.highlightedID }?.name
    }

    // MARK: Days and words

    @Test func aDayIsChosenInTheCalendar() async {
        let (options, menu) = await open()
        menu.open(.add)
        await menu.type("deadline")
        #expect(!menu.asksForDay)
        menu.chooseHighlighted()
        #expect(menu.asksForDay)
        #expect(menu.chosenDay == nil)

        menu.choose(Day(year: 2031, month: 5, day: 9))

        #expect(menu.chosenDay == Day(year: 2031, month: 5, day: 9))
        #expect(options.settings.query.filter?.conditions?.first?.values == ["2031-05-09"])
    }

    @Test func aMenuWithoutEntriesSaysWhatToDo() async {
        let (_, menu) = await open()
        menu.open(.add)
        await menu.type("text")
        menu.chooseHighlighted()
        #expect(menu.entries.isEmpty)
        #expect(menu.emptyText == "Type words and press Return")
    }

    @Test func theSheetNamesEachStepAndLeadsBackOnlyFromNewValues() async throws {
        let (options, menu) = await open()
        menu.open(.add)
        #expect(menu.title == "Add Filter")
        #expect(menu.offersSearch && !menu.canGoBack)
        await menu.type("priority")
        menu.chooseHighlighted()
        #expect(menu.title == "Priority")
        #expect(menu.canGoBack && !menu.offersSearch)
        menu.choose(try #require(menu.entries.first { $0.name == "High" }))
        menu.close()

        let id = try #require(options.conditions.first?.id)
        menu.open(.values(id))
        #expect(menu.title == "Priority")
        #expect(!menu.canGoBack)
        menu.open(.filterOperator(id))
        #expect(menu.title == "Compare")
        #expect(!menu.offersSearch)
    }

    // MARK: Going through the parts of the filter

    @Test func leftAndRightGoThroughThePartsOfTheFilter() async throws {
        let (options, menu) = await open([
            TaskCondition(.priority, .isOneOf, ["high"]), TaskCondition(.deadline, .hasNone)
        ])
        let (priority, deadline) = (options.conditions[0].id, options.conditions[1].id)
        menu.open(.add)
        #expect(menu.place == .bar(.add))
        var steps: [FilterMenuModel.Step?] = []
        for _ in 0..<7 {
            menu.movePart(by: -1)
            steps.append(menu.step)
        }
        #expect(steps == [
            .match, .filterOperator(deadline), .property(deadline), .values(priority), .filterOperator(priority),
            .property(priority), .property(priority)
        ])
        #expect(menu.place == .bar(.property(priority)))
        menu.movePart(by: 1)
        #expect(highlighted(menu) == "is", "it starts at what is chosen")

        // While text is typed the keys belong to it.
        await menu.type("no")
        menu.movePart(by: 1)
        #expect(menu.step == .filterOperator(priority))
    }

    @Test func leavingANewFilterWithoutAValueForgetsIt() async {
        let (options, menu) = await open([TaskCondition(.priority, .isOneOf, ["high"])])
        menu.open(.add)
        await menu.type("deadline")
        menu.chooseHighlighted()
        #expect(menu.newCondition == options.conditions.last?.id)
        #expect(menu.place == .bar(.add), "the menu does not move while a filter is added")
        menu.movePart(by: -1)
        #expect(options.conditions.count == 1)
        #expect(menu.step == .values(options.conditions[0].id))
    }

    @Test func theFirstFilterIsAddedAtTheButton() async {
        let (_, menu) = await open()
        menu.open(.add)
        await menu.type("high")
        menu.movePart(by: -1)
        #expect(menu.place == .button)
        menu.close()
        #expect(menu.place == nil)
    }

    @Test func theMenuChangesHowConditionsAreMatchedAndRemovesThem() async throws {
        let (options, menu) = await open([
            TaskCondition(.priority, .isOneOf, ["high"]), TaskCondition(.deadline, .hasNone)
        ])
        menu.open(.match)
        #expect(names(menu) == ["Match all filters", "Match any filter"])
        #expect(selected(menu) == ["Match all filters"])
        menu.moveHighlight(by: 1)
        menu.chooseHighlighted()
        #expect(options.match == .any)
        #expect(menu.step == nil)

        menu.open(.property(options.conditions[0].id))
        await menu.type("remove")
        menu.chooseHighlighted()
        #expect(options.conditions.map(\.text) == ["Deadline is not set"])

        menu.open(.add)
        await menu.type("remove")
        // It comes last: what was typed may be the start of a value.
        #expect(names(menu) == ["“remove”", "Remove all filters"])
        menu.moveHighlight(by: 1)
        menu.chooseHighlighted()
        #expect(!options.hasFilter)
        #expect(options.settings == ViewSettings())
    }
}
