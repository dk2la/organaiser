import Foundation
import OrganaiserCore
import Testing

/// The menus that set a property of a Task: used on the page, over a list and in the new-Task dialog.
/// "Now" is Friday, 15 January 2027.
@MainActor
struct PropertyMenuModelTests {
    private let commands = makeCommandLayer()
    private let friday = Day(year: 2027, month: 1, day: 15)

    private func names(_ menu: PropertyMenuModel) -> [String] { menu.entries.map(\.name) }
    private func highlighted(_ menu: PropertyMenuModel) -> String? {
        menu.entries.first { $0.id == menu.highlightedID }?.name
    }

    @Test func aPriorityIsChosenWithTheKeyboardAlone() async {
        let menu = PropertyMenuModel.priority(current: .medium)
        #expect(names(menu) == ["No priority", "Urgent", "High", "Medium", "Low"])
        #expect(menu.entries.filter(\.isCurrent).map(\.name) == ["Medium"])
        #expect(highlighted(menu) == "Medium")

        menu.moveHighlight(by: -1)
        #expect(highlighted(menu) == "High")
        #expect(await menu.chooseHighlighted() == .priority(.high))
    }

    @Test func typingFiltersAndHighlightsTheBestMatch() async {
        let menu = PropertyMenuModel.priority(current: .medium)
        menu.text = "u"
        #expect(names(menu) == ["Urgent", "Medium"])
        #expect(highlighted(menu) == "Urgent")

        menu.text = "xyz"
        #expect(names(menu).isEmpty)
        #expect(await menu.chooseHighlighted() == nil)
    }

    @Test func aTextTypedWithTheRussianLayoutMeansTheSameKeys() async {
        let menu = PropertyMenuModel.priority(current: nil)
        menu.text = "гкп"
        #expect(names(menu) == ["Urgent"])

        let days = PropertyMenuModel.day(.deadline, commands: commands, current: nil)
        days.text = "ещвфн"
        #expect(await days.chooseHighlighted() == .day(friday))
        days.text = "завтра"
        #expect(await days.chooseHighlighted() == .day(friday.adding(days: 1)))
    }

    @Test func statusesAreListedInTheirOrder() async throws {
        let statuses = try await commands.statuses()
        let menu = PropertyMenuModel.status(statuses, current: statuses[1])

        #expect(names(menu) == statuses.map(\.name))
        #expect(highlighted(menu) == statuses[1].name)
        menu.text = "prog"
        #expect(await menu.chooseHighlighted() == .status(statuses[2]))
    }

    @Test func aProjectIsFoundByNameOrKey() async throws {
        let home = try await commands.execute(CreateProject(name: "Home", key: "HM"), as: .user)
        let work = try await commands.execute(CreateProject(name: "Work", key: "JOB"), as: .user)
        let menu = PropertyMenuModel.project([home, work], current: nil)

        #expect(names(menu) == ["No Project", "Home", "Work"])
        #expect(highlighted(menu) == "No Project")
        menu.text = "job"
        #expect(await menu.chooseHighlighted() == .project(work))
        menu.text = "no"
        #expect(await menu.chooseHighlighted() == .project(nil))
    }

    @Test func aDateMenuStartsWithNearDays() async {
        let menu = PropertyMenuModel.day(.deadline, commands: commands, current: nil)
        await menu.settle()

        // On a Friday the end of the week is today, so it is not listed again.
        #expect(names(menu) == ["Today", "Tomorrow", "Next week", "In two weeks"])
        #expect(menu.entries.map(\.choice) == [0, 1, 3, 14].map { .day(friday.adding(days: $0)) })
    }

    @Test func aDateIsReadWhileTyping() async {
        let menu = PropertyMenuModel.day(.deadline, commands: commands, current: nil)

        menu.text = "25 jan"
        #expect(await menu.chooseHighlighted() == .day(Day(year: 2027, month: 1, day: 25)))
        menu.text = "завтра"
        #expect(await menu.chooseHighlighted() == .day(friday.adding(days: 1)))
        menu.text = "d"
        await menu.settle()
        #expect(menu.entries.count <= 6)
        menu.text = "nonsense"
        #expect(await menu.chooseHighlighted() == nil)
    }

    @Test func returnRightAfterTypingChoosesWhatWasTyped() async {
        let menu = PropertyMenuModel.day(.plannedDate, commands: commands, current: nil)
        await menu.settle()

        menu.text = "tom"
        menu.text = "in 3 days"

        #expect(await menu.chooseHighlighted() == .day(friday.adding(days: 3)))
    }

    @Test func aSetDateCanBeRemoved() async {
        let menu = PropertyMenuModel.day(.plannedDate, commands: commands, current: friday)
        await menu.settle()

        #expect(names(menu).last == "Remove Planned date")
        #expect(menu.entries.filter(\.isCurrent).map(\.name) == ["Today"])
        menu.text = "remove"
        #expect(await menu.chooseHighlighted() == .day(nil))
    }

    @Test func aSheetOffersAFieldOnlyForDaysAndManyValues() {
        let projects = (1...8).map {
            Project(id: UUID(), name: "Project \($0)", key: "P\($0)", createdAt: .distantPast)
        }
        #expect(PropertyMenuModel.day(.deadline, commands: commands, current: nil).offersSearch)
        #expect(!PropertyMenuModel.priority(current: nil).offersSearch)
        #expect(!PropertyMenuModel.project(Array(projects.prefix(7)), current: nil).offersSearch)
        #expect(PropertyMenuModel.project(projects, current: nil).offersSearch)
        #expect(PropertyMenuModel.priority(current: nil).title == "Priority")
    }

    @Test func severalLabelsAreChosenWithoutLeavingTheMenu() async throws {
        let bug = try await commands.label("Bug", .red)
        let idea = try await commands.label("Idea")
        let menu = PropertyMenuModel.labels([bug, idea], current: [bug])
        #expect(menu.entries.filter(\.isCurrent).map(\.name) == ["Bug"])
        #expect(menu.takesSeveral)
        #expect(menu.title == "Labels")

        menu.text = "id"
        let choice = try #require(await menu.chooseHighlighted())
        #expect(choice == .label(idea, isOn: true))
        #expect(menu.keepsOpen(after: choice))
        #expect(menu.text.isEmpty)
        #expect(menu.entries.filter(\.isCurrent).map(\.name) == ["Bug", "Idea"])
        #expect(highlighted(menu) == "Idea")
        #expect(await menu.chooseHighlighted() == .label(idea, isOn: false))
    }

    @Test func anAgentIsChosenOrRemoved() async throws {
        let menu = PropertyMenuModel.agent(["Claude", "Codex"], current: "Codex")
        #expect(names(menu) == ["No Agent", "Claude", "Codex"])
        #expect(highlighted(menu) == "Codex")
        menu.text = "cl"
        let choice = try #require(await menu.chooseHighlighted())
        #expect(choice == .agent("Claude"))
        #expect(!menu.keepsOpen(after: choice))
    }

    @Test func aLabelThatDoesNotExistCanBeMade() async throws {
        let work = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        let bug = try await commands.label("Bug", .red)
        let menu = PropertyMenuModel.labels([bug], current: [], project: work)
        #expect(names(menu) == ["Bug"])
        menu.text = "bug"
        #expect(names(menu) == ["Bug"])

        menu.text = " Bu "
        #expect(names(menu) == ["Bug", "Create “Bu”", "Create “Bu”"])
        #expect(menu.entries.compactMap(\.detail) == ["Work", "All Projects"])
        #expect(highlighted(menu) == "Bug")

        menu.text = "Polish"
        let choice = try #require(await menu.chooseHighlighted())
        #expect(choice == .newLabel(NewLabel(name: "Polish", color: .orange, project: work)))
        #expect(menu.keepsOpen(after: choice))
        #expect(menu.text.isEmpty)
    }

    @Test func withoutAProjectOnlySharedLabelsAreMade() async {
        let menu = PropertyMenuModel.labels([], current: [])
        menu.text = "Bug"
        #expect(menu.entries.map(\.detail) == ["All Projects"])
        #expect(await menu.chooseHighlighted() == .newLabel(NewLabel(name: "Bug", color: .red, project: nil)))
    }

    @Test func anAgentIsNamedByTyping() async {
        let menu = PropertyMenuModel.agent(["Claude"], current: nil)
        menu.text = "claude"
        #expect(names(menu) == ["Claude"])
        menu.text = "Hermes "
        #expect(await menu.chooseHighlighted() == .agent("Hermes"))
    }
}
