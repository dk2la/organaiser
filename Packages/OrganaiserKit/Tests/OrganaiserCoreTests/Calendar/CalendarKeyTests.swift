import Foundation
@testable import OrganaiserCore
import Testing

/// The keys and the command palette in the Calendar.
@MainActor
struct CalendarKeyTests {
    let bed = CalendarTestbed()
    let window: TaskActionsTestbed
    var model: CalendarModel { bed.model }

    init() async {
        window = TaskActionsTestbed()
        window.actions.screen = bed.model.actions
        window.navigator.show(.calendar)
        await bed.model.refresh()
    }

    private func press(_ keys: PressedKey...) async -> Bool {
        var handled = false
        for key in keys { handled = await window.press(key) }
        await model.settle()
        return handled
    }

    @Test func singleKeysGoToOtherDays() async {
        #expect(await press(.us("j")))
        #expect(model.week.start == day(7))
        #expect(await press(.us("k"), .us("k")))
        #expect(model.week.start == day(-7))
        #expect(await press(.us("t")))
        #expect(model.week.start == day(0))
        #expect(await press(.us("m")))
        #expect(model.mode == .month)
        #expect(await press(.us("w")))
        #expect(model.mode == .week)
    }

    @Test func theyWorkInTheRussianLayout() async {
        #expect(await press(.russian("j", "о")))
        #expect(model.week.start == day(7))
        #expect(await press(.russian("t", "е")))
        #expect(model.week.start == day(0))
    }

    @Test func theyDoNothingWhileTextIsEdited() async {
        #expect(!window.actions.press(.us("j"), target: .text, at: 0))
        #expect(!window.actions.press(.us(.delete, [.command]), target: .text, at: 0))
        await model.settle()
        #expect(model.week.start == day(0))
    }

    @Test func cOpensQuickEntryForANewEvent() async {
        #expect(await press(.us("c")))
        #expect(window.actions.quickEntry.isOpen)
        #expect(window.actions.quickEntry.purpose == .event)
    }

    @Test func arrowsMoveTheHighlightBetweenEvents() async {
        #expect(await press(.us(.downArrow)))
        #expect(bed.highlighted == "Gym")  // The next one from now on.
        _ = await press(.us(.upArrow))
        #expect(bed.highlighted == "Call")
        _ = await press(.us(.leftArrow))
        #expect(bed.highlighted == "Review")
        _ = await press(.us(.leftArrow), .us(.upArrow))
        #expect(bed.highlighted == "Review")
        _ = await press(.us(.rightArrow))
        #expect(bed.highlighted == "Lunch")
        _ = await press(.us(.rightArrow), .us(.rightArrow), .us(.rightArrow))
        #expect(bed.highlighted == "Trip")
        #expect(model.panel == nil)
    }

    @Test func returnOpensThePanelAndItFollowsTheArrows() async {
        _ = await press(.us(.downArrow), .us(.return))
        #expect(model.panel?.title == "Gym")
        _ = await press(.us(.downArrow))
        #expect(model.panel?.title == "Trip")
        #expect(await press(.us(.escape)))
        #expect(model.panel == nil)
        #expect(bed.highlighted == "Trip")
        #expect(await press(.us(.escape)))
        #expect(bed.highlighted == nil)
        #expect(await !press(.us(.escape)))
    }

    @Test func dMovesToAnotherDate() async throws {
        _ = await press(.us(.downArrow))
        #expect(await press(.us("d")))
        let menu = try #require(model.panel?.dayMenu)
        menu.text = "saturday"
        let choice = try #require(await menu.chooseHighlighted())
        model.panel?.choose(choice)
        await model.settle()
        #expect(try bed.event("Gym").start == day(5, hour: 18))
        #expect(model.panel?.dayMenu == nil)
    }

    @Test func commandDeleteDeletesAndCommandZBringsItBack() async throws {
        _ = await press(.us(.downArrow))
        #expect(await press(.us(.delete, [.command])))
        #expect(!bed.titles.contains("Gym"))
        #expect(bed.highlighted == nil)
        #expect(await press(.us("z", [.command])))
        #expect(bed.titles.contains("Gym"))
        #expect(bed.notices == ["Event deleted", "Undone: Removed Event “Gym”"])
        _ = await press(.us("z", [.command]))
        #expect(bed.notices.last == "There is no change to an Event to undo.")
    }

    @Test func anEventOfAReadOnlyCalendarStays() async throws {
        await bed.store.add(.sample("New Year", calendar: CalendarTestbed.holidays, start: day(2, hour: 12)))
        await model.refresh()
        _ = await press(.us(.downArrow))
        #expect(bed.highlighted == "New Year")
        #expect(model.actions.itemActions == [.openTask])
        _ = await press(.us(.delete, [.command]), .us("d"))
        #expect(bed.titles.contains("New Year"))
        #expect(model.panel == nil)
        #expect(bed.notices.count == 2)
    }

    @Test func thePaletteListsTheCalendarFirst() async {
        _ = await press(.us(.downArrow))
        window.actions.perform(.commandPalette)
        let palette = window.actions.palette
        #expect(palette.context == "Gym")
        #expect(palette.sections.prefix(2).map { $0.entries.map(\.title) } == [
            ["Open", "Move to Another Date…", "Delete Event"],
            ["Today", "Previous", "Next", "Show Week", "Show Month"]
        ])
        #expect(palette.sections[0].entries.map(\.keys) == ["↩", "D", "⌘⌫"])
    }

    @Test func theTrackerBehindTheCalendarStaysAsItIs() async throws {
        _ = try await window.bed.commands.execute(CreateTask(title: "One"), as: .user)
        await window.open(.allTasks)
        window.navigator.show(.tracker)
        try window.select("One")
        window.navigator.show(.calendar)
        let log = try await window.log()
        for key in [
            PressedKey.us(.downArrow), .us(.return), .us(.escape), .us(.escape), .us(.escape), .us("x"), .us("s"),
            .us("d"), .us(.delete, [.command]), .us("z", [.command])
        ] { _ = await press(key) }
        #expect(window.selected == ["One"])
        #expect(window.navigator.openTask == nil)
        #expect(try await window.log() == log)
    }
}
