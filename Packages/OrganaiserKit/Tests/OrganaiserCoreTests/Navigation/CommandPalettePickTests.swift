@testable import OrganaiserCore
import Testing

/// The list that a screen shows in the command palette to let the user choose, e.g. a Project for a Note.
@MainActor
struct CommandPalettePickTests {
    private let screen = TaskActionsTestbed()
    private var palette: CommandPaletteModel { screen.actions.palette }

    private func pick(choose: @escaping @MainActor (String) -> Void = { _ in }) {
        palette.pick("Move to Project…", for: "2 Notes", from: [
            .init(id: "none", title: "No Project"),
            .init(id: "org", title: "Organaiser", detail: "ORG", isCurrent: true)
        ], choose: choose)
    }

    @Test func onlyTheOptionsAreShownAndFilteredByNameAndDetail() async {
        pick()
        #expect(palette.prompt == "Move to Project…")
        #expect(palette.context == "2 Notes")
        #expect(palette.sections.map(\.title) == [nil])
        #expect(screen.entries == ["No Project", "Organaiser"])
        await screen.type("org")
        #expect(screen.entries == ["Organaiser"])
        await screen.type("zzz")
        #expect(palette.sections.isEmpty)
    }

    @Test func choosingClosesThePaletteAndTellsTheScreen() async {
        var chosen: [String] = []
        pick { chosen.append($0) }
        palette.moveHighlight(by: 1)
        await palette.chooseHighlighted()
        #expect(chosen == ["org"])
        #expect(!palette.isOpen)
    }

    @Test func afterClosingTheActionsAreBack() async {
        pick()
        palette.goBack()
        #expect(!palette.isOpen)
        await screen.openPalette()
        #expect(palette.context == nil)
        #expect(!screen.entries.contains("Organaiser"))
    }
}
