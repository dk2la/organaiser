@testable import OrganaiserCore
import Testing

/// The settings as pages over the screen the user is on.
@MainActor
struct SettingsPageTests {
    private let screen = TaskActionsTestbed()
    private var navigator: AppNavigator { screen.navigator }

    @Test func theyOpenOverTheScreenAndEscapeLeavesThem() async {
        navigator.show(.calendar)
        screen.actions.perform(.showSettings)
        #expect(navigator.settingsPage == .hotkeys)
        #expect(navigator.selectedArea == .calendar)
        await screen.press(.us(.escape))
        #expect(navigator.path.isEmpty)
        #expect(navigator.selectedArea == .calendar)
    }

    @Test func turningToAnotherPageDoesNotPileThemUp() {
        navigator.open(.drafts)
        navigator.open(settings: .voice)
        navigator.open(settings: .notifications)
        #expect(navigator.path == [.drafts, .settings(.notifications)])
        screen.actions.perform(.showSettings)
        #expect(navigator.settingsPage == .notifications)
    }

    @Test func escapeLeavesEveryPageOfTheTracker() async {
        navigator.show(.tracker)
        navigator.open(.projects)
        await screen.press(.us(.escape))
        #expect(navigator.path.isEmpty)
    }

    @Test(arguments: [
        ("hotk", SettingsPage.hotkeys), ("api", .voice), ("mcp", .agentAccess), ("notif", .notifications)
    ])
    func thePaletteFindsEachPage(text: String, page: SettingsPage) async {
        navigator.show(.notes)
        await screen.openPalette()
        await screen.type(text)
        #expect(screen.entries.contains(page.title))
        await screen.actions.palette.choose("settings:\(page)")
        #expect(navigator.settingsPage == page)
    }
}
