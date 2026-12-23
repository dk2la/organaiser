import Foundation
@testable import OrganaiserCore
import Testing

/// What the user sets with the keyboard on Tasks shows in the view at once, and can be filtered and grouped by.
@MainActor
struct ConnectionViewTests {
    private let screen = TaskActionsTestbed()
    private var actions: TaskActionsModel { screen.actions }
    private var options: ViewOptionsModel { screen.tracker.options }

    /// "One" with a label and an Agent nobody used before, "Two" as its parent and "Three" as what blocks it.
    private func connect() async throws {
        for title in ["One", "Two", "Three"] { try await screen.bed.task(title) }
        await screen.open(.allTasks)
        try screen.select("One")
        await screen.press(.us("l"))
        try await type("Idea")
        await screen.press(.us("a"))
        try await type("Claude")
        await screen.press(.us("p", [.shift, .command]))
        try await screen.choose("Two")
        await screen.press(.us("m"), .us("b"))
        try await screen.choose("Three")
        await refresh()
    }

    /// Types into the open menu, chooses what it highlights and closes it.
    private func type(_ text: String) async throws {
        let menu = try #require(actions.menu?.content)
        menu.text = text
        actions.choose(try #require(await menu.chooseHighlighted()))
        await actions.settle()
        actions.closeMenu()
    }

    private func refresh() async {
        await screen.tracker.refresh()
        actions.update()
    }

    private var titles: [String] { screen.tracker.groups.flatMap(\.allTasks).map(\.title) }

    @Test func aRowKnowsItsBlockerAndTheProgressOfItsSubtasks() async throws {
        try await connect()
        let result = try #require(screen.tracker.result)
        let one = try #require(actions.task(try screen.row("One").task))
        let two = try #require(actions.task(try screen.row("Two").task))
        #expect(result.isBlocked(one))
        #expect(!result.isBlocked(two))
        #expect(result.progress(of: two)?.total == 1)
        #expect(result.parent(of: one)?.title == "Two")
    }

    @Test(arguments: [("Idea", "Label"), ("Claude", "Agent"), ("Two", "Parent"), ("Blocked", "Relation")])
    func theFilterMenuFindsWhatWasSet(value: String, property: String) async throws {
        try await connect()
        await options.load()
        let menu = FilterMenuModel(options: options)
        menu.open(.add)
        await menu.type(value)
        let entry = try #require(menu.entries.first { $0.name == value && $0.detail?.hasPrefix(property) == true })
        menu.choose(entry)
        await refresh()
        #expect(titles == ["One"])
    }

    @Test(arguments: [("Label", "Idea"), ("Agent", "Claude"), ("Parent", "Two")])
    func aViewIsGroupedByWhatWasSet(grouping: String, value: String) async throws {
        try await connect()
        await options.load()
        options.select(grouping: try #require(options.groupings.first { $0.name == grouping }))
        await refresh()
        let group = try #require(screen.tracker.groups.first { $0.name == value })
        #expect(group.allTasks.map(\.title) == ["One"])
    }
}
