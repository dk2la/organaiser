import Foundation
@testable import OrganaiserCore
import Testing

/// The actions for Saved views, by key, from the palette and from the right-click menu.
@MainActor
struct SavedViewActionsTests {
    private let screen = TaskActionsTestbed()
    private var actions: TaskActionsModel { screen.actions }
    private var tracker: TrackerModel { screen.tracker }

    private static let saveKeys = PressedKey.us("v", [.option])
    private static let pinKeys = PressedKey.us("f", [.option])

    /// Pinned views with these names.
    private func pinned(_ names: String...) async throws -> [SavedView] {
        var views: [SavedView] = []
        for name in names { views.append(try await screen.bed.commands.view(name, isPinned: true)) }
        await screen.open(.allTasks)
        return views
    }

    private var pinnedNames: [String] { tracker.pinnedViews.map(\.name) }

    /// Notices name keys on the Mac only. These tests also run for the iPhone.
    private func hint(_ onMac: String, onPhone: String = "") -> String {
        #if os(macOS)
        onMac
        #else
        onPhone
        #endif
    }

    // MARK: Keys

    @Test func oneKeySavesTheOpenViewAndAnotherPinsIt() async throws {
        try await screen.bed.task("One")
        await screen.open(.allTasks, as: .board)
        #expect(await screen.press(Self.saveKeys))
        #expect(tracker.savedView?.name == "All Tasks")
        #expect(tracker.place.layout == .board)
        #expect(actions.notice == "Saved as “All Tasks”." + hint(" ⌥F pins it to the sidebar."))
        #expect(pinnedNames.isEmpty)

        await screen.press(Self.pinKeys)
        #expect(pinnedNames == ["All Tasks"])
        #expect(actions.notice == nil)
        await screen.press(Self.pinKeys)
        #expect(pinnedNames.isEmpty)
    }

    @Test func bothKeysTypedAtOnceSaveAndPin() async throws {
        await screen.open(.allTasks)
        await screen.press(Self.saveKeys, Self.pinKeys)
        #expect(pinnedNames == ["All Tasks"])
    }

    @Test func aViewThatIsNotSavedCannotBePinned() async throws {
        await screen.open(.today)
        #expect(await screen.press(Self.pinKeys))
        #expect(actions.notice == "This view is not saved yet." + hint(" ⌥V saves it."))
        #expect(tracker.savedViews.isEmpty)
    }

    @Test(arguments: [TaskActionsModel.KeyTarget.text, .elsewhere])
    func theKeysTypeTheirCharactersInText(_ target: TaskActionsModel.KeyTarget) async throws {
        await screen.open(.allTasks)
        #expect(!actions.press(Self.saveKeys, target: target, at: 0))
        #expect(!actions.press(Self.pinKeys, target: target, at: 0))
        await actions.settle()
        #expect(tracker.savedViews.isEmpty)
        #expect(actions.notice == nil)
        // No menu item may take them either: it would do so while text is being typed.
        #expect(AppAction.saveView.menuKeys == nil)
        #expect(AppAction.pinView.menuKeys == nil)
    }

    @Test func theKeysAreQuietOutsideTheViewsAndWhileTheKeyIsHeld() async throws {
        await screen.open(.allTasks)
        #expect(actions.press(Self.saveKeys, isRepeat: true, at: 0))
        screen.navigator.show(.calendar)
        #expect(await !screen.press(Self.saveKeys))
        #expect(tracker.savedViews.isEmpty)
    }

    @Test func aSearchCannotBeSaved() async throws {
        try await screen.bed.task("One")
        await screen.open(.allTasks)
        tracker.search.text = "One"
        await tracker.search.search()
        await screen.press(Self.saveKeys)
        #expect(tracker.savedViews.isEmpty)
        #expect(actions.notice == "The results of a search cannot be saved as a view.")
        #expect(actions.openViewActions.isEmpty)
    }

    // MARK: Menus

    @Test func theMenuOffersWhatTheViewAllows() async throws {
        let views = try await pinned("A", "B")
        #expect(actions.openViewActions == [[.saveView]])
        #expect(actions.savedViewActions(for: views[0].id)
            == [[.pinView, .editView, .duplicateView], [.moveViewDown], [.deleteView]])
        #expect(actions.savedViewActions(for: views[1].id)
            == [[.pinView, .editView, .duplicateView], [.moveViewUp], [.deleteView]])
        #expect(actions.title(of: .pinView, savedView: views[0].id) == "Unpin from Sidebar")
        #expect(actions.title(of: .pinView) == "Pin to Sidebar")

        await screen.open(.saved(views[0].id))
        tracker.switchLayout()
        #expect(actions.openViewActions.first == [.saveView])
        #expect(actions.openViewActions.dropFirst().first == [.saveViewChanges, .resetView])
        #expect(!actions.savedViewActions(for: views[1].id).joined().contains(.resetView))
    }

    @Test func aViewIsChangedFromTheSidebarWithoutOpeningIt() async throws {
        let views = try await pinned("A", "B", "C")
        actions.perform(.moveViewDown, onSavedView: views[0].id)
        actions.perform(.moveViewDown, onSavedView: views[0].id)
        actions.perform(.moveViewDown, onSavedView: views[0].id)
        await actions.settle()
        #expect(pinnedNames == ["B", "C", "A"])
        actions.perform(.moveViewUp, onSavedView: views[2].id)
        await actions.settle()
        #expect(pinnedNames == ["C", "B", "A"])
        actions.perform(.pinView, onSavedView: views[1].id)
        await actions.settle()
        #expect(pinnedNames == ["C", "A"])
        #expect(tracker.view == .allTasks)
    }

    @Test func deletingCanBeUndone() async throws {
        let views = try await pinned("A", "B")
        actions.perform(.deleteView, onSavedView: views[0].id)
        await actions.settle()
        #expect(pinnedNames == ["B"])
        #expect(actions.notice == "Deleted “A”."
            + hint(" ⌘Z brings it back.", onPhone: " The Activity log can bring it back."))
        await screen.press(.us("z", [.command]))
        #expect(pinnedNames == ["A", "B"])
    }

    @Test func aCopyOpensInTheTracker() async throws {
        let views = try await pinned("A")
        screen.navigator.show(.calendar)
        actions.perform(.duplicateView, onSavedView: views[0].id)
        await actions.settle()
        #expect(screen.navigator.selectedArea == .tracker)
        #expect(tracker.savedView?.name == "A 2")
    }

    @Test func changesAreSavedAndReset() async throws {
        let views = try await pinned("A")
        await screen.open(.saved(views[0].id))
        tracker.switchLayout()
        actions.perform(.resetView)
        await actions.settle()
        #expect(tracker.place.layout == .list)
        tracker.switchLayout()
        actions.perform(.saveViewChanges)
        await actions.settle()
        #expect(!tracker.hasUnsavedViewChanges)
        #expect(tracker.savedView?.settings.effectiveLayout == .board)
    }

    // MARK: Dragging

    @Test func aDraggedViewTakesThePlaceOfTheOneItIsDroppedOn() async throws {
        let views = try await pinned("A", "B", "C")
        #expect(actions.dropsBelow(views[0].id, on: views[2].id))
        #expect(actions.dropSavedView(views[0].id, on: views[2].id))
        await actions.settle()
        #expect(pinnedNames == ["B", "C", "A"])
        #expect(!actions.dropsBelow(views[0].id, on: views[1].id))
        #expect(actions.dropSavedView(views[0].id, on: views[1].id))
        await actions.settle()
        #expect(pinnedNames == ["A", "B", "C"])
        #expect(!actions.dropSavedView(views[0].id, on: views[0].id))
        #expect(!actions.dropSavedView(UUID(), on: views[0].id))
    }

    @Test(arguments: [(0, 3, "BCA"), (0, 2, "BAC"), (2, 0, "CAB"), (1, 1, "ABC"), (1, 2, "ABC")])
    func aRowOfTheListIsMoved(from source: Int, to offset: Int, order: String) async throws {
        _ = try await pinned("A", "B", "C")
        actions.movePinnedViews(from: [source], to: offset)
        await actions.settle()
        #expect(pinnedNames.joined() == order)
    }

    // MARK: Palette

    @Test func thePaletteChangesTheOpenView() async throws {
        let views = try await pinned("Hot")
        await screen.openPalette(typing: "pin")
        #expect(screen.entries.isEmpty)
        actions.palette.close()

        await screen.open(.saved(views[0].id))
        await screen.openPalette(typing: "unpin")
        #expect(screen.entries == ["Unpin from Sidebar"])
        await actions.palette.chooseHighlighted()
        await actions.settle()
        #expect(pinnedNames.isEmpty)

        await screen.openPalette(typing: "rename")
        #expect(screen.entries == ["Edit Name and Icon…"])
        await actions.palette.chooseHighlighted()
        await actions.settle()
        #expect(actions.savedViewEditor?.name == "Hot")
    }

    // MARK: Name and icon

    @Test func nameAndIconAreChangedTogether() async throws {
        let editor = try await editor(of: "Hot")
        editor.name = "  Now "
        editor.icon = .star
        #expect(await editor.save())
        #expect(tracker.savedViews.map(\.name) == ["Now"])
        #expect(tracker.savedViews.map(\.icon) == [.star])
        #expect(try await screen.log().prefix(2) == ["edit_saved_view", "create_saved_view"])
    }

    @Test func aNameThatIsEmptyOrTakenIsRefused() async throws {
        try await screen.bed.commands.view("Later")
        let editor = try await editor(of: "Hot")
        editor.name = " "
        #expect(!editor.canSave)
        #expect(await !editor.save())
        editor.name = "later"
        #expect(await !editor.save())
        #expect(editor.errorMessage == "There is already a Saved view named “Later”.")
        #expect(tracker.errorMessage == nil)
    }

    @Test func onlyWhatWasChangedIsSaved() async throws {
        let editor = try await editor(of: "Hot")
        #expect(await editor.save())
        #expect(try await screen.log() == ["create_saved_view"])
        try await screen.bed.commands.edit("Hot", name: "Renamed elsewhere")
        editor.icon = .flame
        #expect(await editor.save())
        #expect(tracker.savedViews.map(\.name) == ["Renamed elsewhere"])
        #expect(tracker.savedViews.map(\.icon) == [.flame])
    }

    private func editor(of name: String) async throws -> SavedViewEditorModel {
        let view = try await screen.bed.commands.view(name)
        await screen.open(.allTasks)
        actions.perform(.editView, onSavedView: view.id)
        await actions.settle()
        return try #require(actions.savedViewEditor)
    }
}
