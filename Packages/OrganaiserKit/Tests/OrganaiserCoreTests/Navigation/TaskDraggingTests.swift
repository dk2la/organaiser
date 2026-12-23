import Foundation
@testable import OrganaiserCore
import Testing

/// Dragging Tasks over the list and the board: where they land, what they get, and what refuses them.
@MainActor
struct TaskDraggingTests {
    private let screen = TaskActionsTestbed()
    private var actions: TaskActionsModel { screen.actions }
    private var outline: [String] {
        screen.tracker.groups.flatMap(\.parts).filter { !$0.tasks.isEmpty }.map { part in
            "\([part.group.name, part.subgroup?.name].compactMap { $0 }.joined(separator: "/")): "
                + part.tasks.map(\.title).joined(separator: ", ")
        }
    }

    // MARK: Within a group

    @Test func theLineShowsWhereTheTaskLands() async throws {
        try await tasks("A", "B", "C")
        await screen.open(.allTasks)
        actions.startDrag(try screen.row("A"))
        #expect(try over("C", lower: false) == .above(try id("C")))
        #expect(try over("B", lower: true) == .above(try id("C")))
        #expect(try over("C", lower: true) == .below(try id("C")))
        #expect(try over(.header, of: "Backlog") == .above(try id("A")))
        #expect(try over(.rest, of: "Backlog") == .below(try id("C")))
        #expect(try await drop("B", lower: true))
        #expect(outline == ["Backlog: B, A, C"])
        #expect(actions.dropMark == nil)
    }

    @Test func aDropIsOneEntryAndOneUndoAlsoWithAnotherGroup() async throws {
        try await tasks("A", "B", "C")
        try await screen.bed.task("D", category: .started)
        try await screen.bed.task("E", category: .started)
        await screen.open(.allTasks)
        let before = try await screen.log().count
        try screen.select("C", "A")
        actions.startDrag(try screen.row("A"))
        #expect(try await drop("D", lower: true))
        #expect(Set(outline) == ["In Progress: E, D, A, C", "Backlog: B"])
        #expect(screen.selected == ["A", "C"])
        #expect(try await screen.log().count == before + 1)
        await screen.press(.us("z", [.command]))
        #expect(outline.contains("Backlog: A, B, C") && outline.contains("In Progress: E, D"))
    }

    @Test func aDropWhereTheTasksAreChangesNothing() async throws {
        try await tasks("A", "B", "C")
        await screen.open(.allTasks)
        let before = try await screen.log().count
        for (row, lower) in [("A", true), ("B", false), ("B", true), ("C", false)] {
            actions.startDrag(try screen.row("B"))
            #expect(try await drop(row, lower: lower))
        }
        #expect(outline == ["Backlog: A, B, C"])
        #expect(try await screen.log().count == before)
    }

    @Test func selectedTasksOfDifferentGroupsGatherWhereTheyAreDropped() async throws {
        try await tasks("A", "B", "C")
        try await screen.bed.task("D", category: .started)
        await screen.open(.allTasks)
        try screen.select("A", "D")
        actions.startDrag(try screen.row("D"))
        #expect(try await drop("B", lower: true))
        #expect(outline == ["Backlog: B, A, D, C"])
    }

    @Test func aRowBesideTheSelectionGoesAlone() async throws {
        try await tasks("A", "B", "C")
        await screen.open(.allTasks)
        try screen.select("A")
        #expect(actions.startDrag(try screen.row("C")).map(\.title) == ["C"])
        #expect(try await drop("A", lower: false))
        #expect(outline == ["Backlog: C, A, B"])
    }

    // MARK: Into another group

    @Test func aStatusCategoryGivesTheFirstStatusOfTheTasksOwnSet() async throws {
        _ = try await screen.bed.project("Work", "WORK")
        try await screen.bed.task("Work", in: "WORK")
        try await screen.bed.task("Free")
        try await screen.bed.task("Now", category: .started)
        await screen.open(.allTasks, as: .board)
        try screen.select("Work", "Free")
        actions.startDrag(try screen.row("Free"))
        #expect(try await drop(.rest, of: "Unstarted"))
        let moved = try group("Unstarted").tasks
        #expect(moved.map(\.title) == ["Work", "Free"])
        for task in moved {
            let status = try #require(screen.tracker.result?.status(of: task))
            #expect(status.projectID == task.projectID)
            #expect(status.category == .unstarted)
        }
    }

    @Test func anEmptyColumnShowsTheLineAtItsStart() async throws {
        try await tasks("A")
        await screen.open(.withoutProject, as: .board)
        actions.startDrag(try screen.row("A"))
        #expect(try await answer(.rest, of: "In Progress") == .first)
        #expect(try await drop(.rest, of: "In Progress"))
        #expect(outline == ["In Progress: A"])
    }

    @Test func closedTasksAreOrderedByWhenTheyWereClosed() async throws {
        try await tasks("A", "B")
        for title in ["X", "Y"] { try await screen.bed.task(title, category: .completed) }
        await screen.open(.withoutProject, as: .board)
        actions.startDrag(try screen.row("X"))
        #expect(refusal(try over("Y", lower: false))?.contains("closed") == true)
        actions.startDrag(try screen.row("A"))
        // Into the closed ones: no line, the latest closed is first.
        #expect(try await answer(.rest, of: "Done") == .anywhere)
        #expect(try await drop(.rest, of: "Done"))
        #expect(try group("Done").tasks.first?.title == "A")
        // An open one stays above the closed ones.
        let options = screen.tracker.options
        options.select(grouping: try #require(options.groupings.first { $0.name == "Priority" }))
        await refresh()
        actions.startDrag(try screen.row("B"))
        #expect(try over(.rest, of: "No priority") == .above(try id("A")))
    }

    @Test func priorityAndNoneAreSetByDropping() async throws {
        try await tasks("A", "B")
        try await screen.bed.task("High", priority: .high)
        await group(by: "Priority")
        actions.startDrag(try screen.row("B"))
        #expect(try await drop("High", lower: false))
        #expect(outline == ["High: B, High", "No priority: A"])
        actions.startDrag(try screen.row("High"))
        #expect(try await drop("A", lower: true))
        #expect(outline == ["High: B", "No priority: A, High"])
    }

    @Test func fromOneLabelToAnotherOnlyThatLabelIsReplaced() async throws {
        for name in ["Bug", "Idea", "Web"] { _ = try await run(CreateLabel(name: name)) }
        _ = try await run(CreateTask(title: "Both", labels: ["Bug", "Web"]))
        _ = try await run(CreateTask(title: "Other", labels: ["Idea"]))
        await group(by: "Label")
        actions.startDrag(try row("Both", in: "Bug"))
        #expect(try await drop("Other", lower: true))
        #expect(outline == ["Idea: Other, Both", "Web: Both"])
        // Into a group it is in already: only the other label goes.
        actions.startDrag(try row("Both", in: "Web"))
        #expect(try await drop("Other", lower: false))
        #expect(outline == ["Idea: Both, Other"])
        _ = try await run(CreateTask(title: "Plain"))
        await refresh()
        actions.startDrag(try row("Both", in: "Idea"))
        #expect(try await drop("Plain", lower: true))
        #expect(outline == ["Idea: Other", "No label: Plain, Both"])
    }

    @Test func whereAColumnAndASwimlaneMeetATaskGetsBoth() async throws {
        try await screen.bed.task("A", priority: .high)
        try await screen.bed.task("B", priority: .low, category: .started)
        await screen.open(.withoutProject, as: .board)
        let options = screen.tracker.options
        options.select(subgrouping: try #require(options.subgroupings.first { $0.name == "Priority" }))
        await refresh()
        let before = try await screen.log().count
        actions.startDrag(try rowInParts("A"))
        let lane = try #require(screen.tracker.lanes?.first { $0.name == "Low" })
        let cell = DropArea(try group("In Progress").part(in: lane), .rest)
        actions.dragOver(cell)
        await actions.settle()
        #expect(actions.dropMark?.kind == .below(try id("B")))
        actions.drop(on: cell)
        await actions.settle()
        #expect(outline == ["In Progress/Low: B, A"])
        #expect(try await screen.log().count == before + 1)
    }

    // MARK: Refusing

    @Test func anotherOrderTakesNoPlaceButOtherGroups() async throws {
        try await screen.bed.task("A", priority: .high)
        try await screen.bed.task("B", priority: .low)
        try await screen.bed.task("C", priority: .low, category: .started)
        await screen.open(.allTasks)
        let options = screen.tracker.options
        options.select(ordering: try #require(options.orderings.first { $0.name == "Priority" }))
        await refresh()
        actions.startDrag(try screen.row("A"))
        #expect(refusal(try over("B", lower: true))?.contains("ordered by Priority") == true)
        #expect(!(try await drop("B", lower: true)))
        actions.startDrag(try screen.row("A"))
        #expect(try await answer(.row(try id("C")), of: "In Progress") == .anywhere)
        #expect(try await drop("C", lower: true))
        #expect(try group("In Progress").tasks.map(\.title) == ["A", "C"])
    }

    @Test func todayRefusesAndSearchResultsCannotBeDragged() async throws {
        try await screen.bed.task("Late", deadline: .december(13))
        try await screen.bed.task("Now", planned: .december(14))
        await screen.open(.today)
        actions.startDrag(try screen.row("Late"))
        #expect(refusal(try over("Now", lower: false)) != nil)
        #expect(!(try await drop("Now", lower: false)))
        screen.tracker.search.text = "Now"
        await screen.tracker.search.search()
        #expect(!actions.canDrag)
        #expect(actions.startDrag(.init(group: TaskActionsModel.searchGroup, task: try id("Now"))).isEmpty)
    }

    @Test func anEpicRefusesTasksOfOtherProjects() async throws {
        _ = try await screen.bed.project("Home", "HOME")
        _ = try await screen.bed.project("Work", "WORK")
        try await screen.bed.commands.epic("Launch", in: "WORK")
        _ = try await run(CreateTasks([
            NewTask(title: "In", fields: TaskFields(projectKey: "WORK", epic: "Launch"))]))
        try await screen.bed.task("Home", in: "HOME")
        try await screen.bed.task("Work", in: "WORK")
        await group(by: "Epic")
        actions.startDrag(try screen.row("Home"))
        #expect(refusal(try over("In", lower: false)) == "This group is for Tasks of Work. This Task is not.")
        #expect(!(try await drop("In", lower: false)))
        actions.startDrag(try screen.row("Work"))
        #expect(try await drop("In", lower: false))
        #expect(try await screen.bed.commands.place(of: "WORK-2") == "Launch / -")
        try screen.select("Home", "Work")
        actions.startDrag(try screen.row("Home"))
        #expect(refusal(try over("In", lower: false))?.contains("HOME-1 is not") == true)
    }

    @Test func aParentThatWouldFormALoopIsRefusedByTheCommandsThemselves() async throws {
        let trip = try await run(CreateTask(title: "Trip"))
        let pack = try await run(CreateTasks([
            NewTask(title: "Pack", fields: TaskFields(parent: trip.key.description))]))
        let key = try #require(pack.first).key.description
        _ = try await run(CreateTasks([NewTask(title: "Socks", fields: TaskFields(parent: key))]))
        await group(by: "Parent")
        let before = try await screen.log().count
        actions.startDrag(try screen.row("Trip"))
        // The answer is not there at once, and until then nothing is promised.
        #expect(try over("Socks", lower: true) == nil)
        await actions.settle()
        #expect(refusal(actions.dropMark?.kind)?.contains("is itself a subtask") == true)
        #expect(!(try await drop("Socks", lower: true)))
        #expect(try await screen.log().count == before)
        #expect(actions.tracker.errorMessage == nil)
    }

    @Test func leavingAnAreaClearsOnlyItsOwnMark() async throws {
        try await tasks("A", "B", "C")
        await screen.open(.allTasks)
        actions.startDrag(try screen.row("A"))
        let (old, new) = (try area("B"), try area("C"))
        actions.dragOver(old)
        actions.dragOver(new)
        actions.dragLeft(old)
        #expect(actions.dropMark != nil)
        actions.dragLeft(new)
        #expect(actions.dropMark == nil)
        #expect(actions.dragOver(old))
    }

    // MARK: With the keyboard

    /// A property that a drop can set and that has no key yet fails here.
    @Test func whatADropSetsHasAKeyToo() {
        var withKey = Set(EditableProperty.allCases.filter { !$0.action.shortcuts.isEmpty }.map(\.taskProperty))
        if !AppAction.setParent.shortcuts.isEmpty { withKey.insert(.parent) }
        let groupable = TaskProperty.allCases.filter { $0.definition.isGroupable && $0 != .today }
        // The Status menu sets a category too, and the epic menu a milestone. Sprint comes with #93.
        let known: Set<TaskProperty> = [.statusCategory, .milestone, .sprint]
        #expect(groupable.filter { !withKey.contains($0) && !known.contains($0) } == [])
    }

}

// MARK: Help

extension TaskDraggingTests {
    private func tasks(_ titles: String...) async throws {
        for title in titles { try await screen.bed.task(title) }
    }

    private func run<C: Command>(_ command: C) async throws -> C.Output {
        screen.bed.clock.advance(by: 1)
        return try await screen.bed.commands.execute(command, as: .user)
    }

    private func refresh() async {
        await screen.tracker.refresh()
        actions.update()
    }

    private func group(by name: String) async {
        await screen.open(.allTasks)
        let options = screen.tracker.options
        if let grouping = options.groupings.first(where: { $0.name == name }) {
            options.select(grouping: grouping)
        } else {
            Issue.record("No grouping \(name)")
        }
        await refresh()
    }

    private func group(_ name: String) throws -> TaskGroup {
        try #require(screen.tracker.groups.first { $0.name == name })
    }

    private func id(_ title: String) throws -> Task.ID { try screen.row(title).task }

    private func row(_ title: String, in name: String) throws -> TaskActionsModel.Row {
        TaskActionsModel.Row(group: try group(name).id, task: try id(title))
    }

    /// The row of a Task in divided groups.
    private func rowInParts(_ title: String) throws -> TaskActionsModel.Row {
        let task = try id(title)
        let part = screen.tracker.groups.flatMap(\.parts).first { $0.tasks.contains { $0.id == task } }
        return TaskActionsModel.Row(group: try #require(part).id, task: task)
    }

    private func area(_ title: String) throws -> DropArea {
        let row = try screen.row(title)
        return DropArea(GroupPart(try #require(screen.tracker.groups.first { $0.id == row.group })), .row(row.task))
    }

    /// What shows at once with the pointer over a row.
    private func over(_ title: String, lower: Bool) throws -> DropMark.Kind? {
        actions.dragOver(try area(title), inLowerHalf: lower)
        return actions.dropMark?.kind
    }

    private func over(_ spot: DropArea.Spot, of name: String) throws -> DropMark.Kind? {
        actions.dragOver(DropArea(GroupPart(try group(name)), spot))
        return actions.dropMark?.kind
    }

    /// What shows once the command layer has answered.
    private func answer(_ spot: DropArea.Spot, of name: String) async throws -> DropMark.Kind? {
        _ = try over(spot, of: name)
        await actions.settle()
        return actions.dropMark?.kind
    }

    private func drop(_ title: String, lower: Bool) async throws -> Bool {
        try await drop(on: try area(title), lower: lower)
    }

    private func drop(_ spot: DropArea.Spot, of name: String) async throws -> Bool {
        try await drop(on: DropArea(GroupPart(try group(name)), spot), lower: false)
    }

    private func drop(on area: DropArea, lower: Bool) async throws -> Bool {
        actions.dragOver(area, inLowerHalf: lower)
        await actions.settle()
        let isDropped = actions.drop(on: area, inLowerHalf: lower)
        await actions.settle()
        return isDropped
    }

    private func refusal(_ mark: DropMark.Kind?) -> String? {
        guard case .refused(let reason) = mark else { return nil }
        return reason
    }
}
