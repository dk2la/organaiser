import Foundation
import OrganaiserCore
import Testing

/// Adding and editing filters in the menu, with the keyboard alone.
@MainActor
struct FilterMenuModelTests {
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

    // MARK: Adding

    @Test func aFilterIsAddedWithTheKeyboardAlone() async {
        let (options, menu) = await open()
        menu.open(.add)
        await menu.type("prio")
        #expect(names(menu).first == "Priority")
        menu.chooseHighlighted()
        #expect(names(menu) == ["Urgent", "High", "Medium", "Low", "No priority"])

        menu.moveHighlight(by: 1)
        menu.chooseHighlighted()
        // The menu stays open for more values, and the highlight stays where it was.
        #expect(selected(menu) == ["High"])
        #expect(highlighted(menu) == "High")
        await menu.type("low")
        menu.chooseHighlighted()
        menu.close()

        #expect(options.conditions.map(\.text) == ["Priority is any of High, Low"])
        #expect(menu.step == nil)
        #expect(menu.entries.isEmpty)
    }

    @Test func typingAValueFindsItWithoutItsProperty() async throws {
        _ = try await bed.project("Highway", "ROAD")
        let (options, menu) = await open([TaskCondition(.priority, .isOneOf, ["low"])])
        menu.open(.add)
        await menu.type("high")
        #expect(names(menu) == ["High", "Highway", "“high”"])
        #expect(menu.entries.map(\.detail) == ["Priority", "Project", "Text"])

        menu.chooseHighlighted()

        #expect(menu.step == nil)
        #expect(options.conditions.map(\.text) == ["Priority is any of Low, High"])

        // Choosing it again does not take it out.
        menu.open(.add)
        await menu.type("high")
        menu.chooseHighlighted()
        #expect(options.conditions.map(\.text) == ["Priority is any of Low, High"])
    }

    @Test func aProjectIsFoundByItsKeyAndAStatusByItsProject() async throws {
        _ = try await bed.project("Organaiser", "ORG")
        _ = try await bed.project("Work", "WRK")
        let (options, menu) = await open()

        menu.open(.values(try #require(options.addCondition(on: .project))))
        #expect(options.conditions.isEmpty, "opening a menu ends what was edited before")

        menu.open(.add)
        await menu.type("project")
        menu.chooseHighlighted()
        await menu.type("wrk")
        #expect(names(menu) == ["Work"])
        menu.close()

        menu.open(.add)
        await menu.type("backlog")
        #expect(menu.entries.compactMap(\.detail) == [
            "Status, No Project", "Status, Organaiser", "Status, Work", "Status category", "Text"
        ])
    }

    @Test func aPropertyThatCannotDifferIsNotOffered() async throws {
        _ = try await bed.project("Organaiser", "ORG")
        let (_, all) = await open()
        let (_, own) = await open(base: .project("ORG"))
        all.open(.add)
        own.open(.add)

        #expect(names(all).starts(with: [
            "Project", "Status", "Status category", "Priority", "Deadline", "Planned date", "Relation", "Created",
            "Completed"
        ]))
        #expect(!names(own).contains("Project"))
    }

    @Test func labelsAreOfferedOnceThereAreSomeAndAConditionTakesSeveral() async throws {
        let bug = try await bed.commands.label("Bug", .red)
        try await bed.commands.label("Idea")
        let (options, menu) = await open()

        menu.open(.add)
        await menu.type("bug")
        #expect(menu.entries.first?.detail == "Label")
        #expect(menu.entries.first?.icon == .label(.red))
        menu.chooseHighlighted()
        #expect(options.conditions.map(\.text) == ["Label includes Bug"])

        menu.open(.values(options.conditions[0].id))
        #expect(names(menu) == ["Bug", "Idea", "No label"])
        menu.moveHighlight(by: 1)
        menu.chooseHighlighted()
        #expect(options.conditions.map(\.text) == ["Label includes any of Bug, Idea"])
        #expect(options.settings.query.filter?.conditions?.first?.values?.first == bug.id.uuidString)
    }

    @Test func goingBackFromTheValuesLeadsToTheProperties() async {
        let (options, menu) = await open()
        menu.open(.add)
        await menu.type("priority")
        menu.chooseHighlighted()

        #expect(menu.back())
        #expect(menu.step == .add)
        #expect(options.conditions.isEmpty)
        #expect(!menu.back())
    }

    @Test func aMenuClosedWithoutAValueLeavesNothing() async {
        let (options, menu) = await open()
        menu.open(.add)
        await menu.type("priority")
        menu.chooseHighlighted()
        menu.close()

        #expect(options.conditions.isEmpty)
        #expect(options.settings == ViewSettings())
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

    // MARK: Moving

    @Test func theHighlightStopsAtTheEndsAndStartsAgainWhenTyping() async {
        let (_, menu) = await open([TaskCondition(.priority, .isOneOf, ["high"])])
        menu.open(.values(1))
        #expect(highlighted(menu) == "Urgent")

        menu.moveHighlight(by: -1)
        #expect(highlighted(menu) == "Urgent")
        menu.moveHighlight(by: 10)
        #expect(highlighted(menu) == "No priority")

        await menu.type("m")
        #expect(names(menu) == ["Medium"])
        #expect(highlighted(menu) == "Medium")
        await menu.type("nothing like it")
        #expect(menu.highlightedID == nil)
        menu.chooseHighlighted()
        #expect(menu.step == .values(1))
    }

    // MARK: Editing a part

    @Test func eachPartHasItsOwnMenu() async throws {
        let (options, menu) = await open([TaskCondition(.deadline, .isOneOf, ["today"])])
        let id = try #require(options.conditions.first).id

        menu.open(.filterOperator(id))
        #expect(names(menu) == ["is", "is not", "is before", "is after", "is not set", "is set"])
        #expect(selected(menu) == ["is"])
        await menu.type("before")
        menu.chooseHighlighted()
        #expect(menu.step == nil)

        menu.open(.property(id))
        #expect(selected(menu) == ["Deadline"])
        await menu.type("planned")
        menu.chooseHighlighted()
        #expect(menu.step == nil)

        menu.open(.values(id))
        #expect(selected(menu) == ["Today"])
        await menu.type("tomorrow")
        menu.chooseHighlighted()
        // "is before" takes one value, so the menu is done.
        #expect(menu.step == nil)
        #expect(options.conditions.map(\.text) == ["Planned date is before Tomorrow"])

        // A property with other values asks for them.
        menu.open(.property(id))
        await menu.type("priority")
        menu.chooseHighlighted()
        #expect(menu.step == .values(id))
    }

    @Test func noValueIsAValueOfItsOwn() async throws {
        let (options, menu) = await open([TaskCondition(.priority, .isOneOf, ["low"])])
        let id = try #require(options.conditions.first).id
        menu.open(.values(id))
        await menu.type("no")
        menu.chooseHighlighted()
        #expect(options.conditions.map(\.text) == ["Priority is not set"])

        menu.open(.values(id))
        #expect(selected(menu) == ["No priority"])
        menu.chooseHighlighted()
        #expect(options.conditions.map(\.text) == ["Priority is Urgent"])
    }

    @Test func aValueThatIsGoneCanBeTakenOut() async throws {
        let gone = UUID().uuidString
        _ = try await bed.project("Work", "WORK")
        let (options, menu) = await open([TaskCondition(.project, .isOneOf, [gone, "WORK"])])
        menu.open(.values(try #require(options.conditions.first).id))
        #expect(names(menu) == ["Work", "Unknown Project", "No Project"])
        #expect(selected(menu) == ["Work", "Unknown Project"])

        menu.choose(menu.entries[1])

        #expect(options.conditions.map(\.text) == ["Project is Work"])
    }

    // MARK: Days and text

    @Test func daysAreReadInWordsAndNumbers() async throws {
        let (options, menu) = await open([TaskCondition(.deadline, .isOneOf, ["2026-12-31"])])
        let id = try #require(options.conditions.first).id
        menu.open(.values(id))
        #expect(names(menu) == [
            "Today", "Yesterday", "Tomorrow", "This week", "Last week", "Next week", "This month", "Last month",
            "Next month", "Thu, Dec 31", "No Deadline"
        ])
        #expect(selected(menu) == ["Thu, Dec 31"])

        // In words the relative day comes first, in numbers the fixed one.
        await menu.type("завтра")
        #expect(names(menu) == ["Tomorrow", "Tue, Dec 15"])
        await menu.type("15.12")
        #expect(names(menu) == ["Tue, Dec 15", "Tomorrow"])
        await menu.type("25 dec")
        #expect(names(menu) == ["Fri, Dec 25"])
        menu.chooseHighlighted()

        #expect(options.settings.query.filter?.conditions?.first?.values == ["2026-12-31", "2026-12-25"])
    }

    @Test func textIsWhateverTheUserTypes() async throws {
        let (options, menu) = await open()
        menu.open(.add)
        await menu.type("text")
        menu.chooseHighlighted()
        #expect(menu.entries.isEmpty)

        await menu.type(" milk ")
        menu.chooseHighlighted()
        await menu.type("Milk")
        #expect(names(menu) == ["“milk”"])
        await menu.type("eggs")
        menu.chooseHighlighted()

        #expect(options.conditions.map(\.text) == ["Text includes any of “milk”, “eggs”"])
    }
}
