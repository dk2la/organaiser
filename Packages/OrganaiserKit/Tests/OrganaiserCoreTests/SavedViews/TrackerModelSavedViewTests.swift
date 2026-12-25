import Foundation
import OrganaiserCore
import Testing

/// Saved views in the Tracker, read from the model the way the screen does.
@MainActor
struct TrackerModelSavedViewTests {
    private let bed = ViewTestbed()
    private let unsaved = InMemoryUnsavedViewStore()
    private let tracker: TrackerModel

    private static let urgent = ViewSettings(query: ViewQuery(
        filter: TaskFilter(conditions: [TaskCondition(.priority, .isOneOf, ["urgent"])]), grouping: .priority))

    init() {
        tracker = TrackerModel(commands: bed.commands, unsavedViews: unsaved)
    }

    // MARK: Opening

    @Test func aSavedViewOpensLikeAnyOtherAndKeepsItsPlace() async throws {
        try await bed.task("Fire", priority: .urgent)
        try await bed.task("Later")
        let view = try await bed.commands.view("Hot", Self.urgent)
        await tracker.refresh()
        #expect(tracker.savedViews == [view])

        await open(view)
        #expect(tracker.outline == ["Urgent: Fire"])
        #expect(tracker.savedView == view)
        tracker.rememberScroll(300, of: tracker.place)
        tracker.open(.today)
        #expect(tracker.savedView == nil)
        tracker.open(.saved(view.id))
        #expect(tracker.outline == ["Urgent: Fire"])  // At once.
        #expect(tracker.scrollOffset() == 300)
    }

    @Test func aViewOpenedBeforeTheListIsLoadedShowsItsTasks() async throws {
        try await bed.task("Fire", priority: .urgent)
        try await bed.task("Later")
        await open(try await bed.commands.view("Hot", Self.urgent))
        #expect(tracker.outline == ["Urgent: Fire"])
        #expect(!tracker.hasUnsavedViewChanges)
    }

    @Test func aViewOfAProjectInTrashOpensAndSaysSo() async throws {
        let work = try await bed.project("Work", "WORK")
        try await bed.task("Report", in: "WORK")
        let view = try await bed.commands.view("Job", ViewSettings(query: ViewQuery(filter: .project(work.key))))
        await open(view)
        #expect(tracker.missingProjects.isEmpty)

        _ = try await bed.commands.execute(DeleteProject(projectKey: "WORK"), as: .user)
        await tracker.refresh()
        #expect(tracker.view == .saved(view.id))
        #expect(tracker.missingProjects.map(\.text) == ["Project WORK “Work” is in Trash."])
        // Without the condition nothing is missing, although that is not saved.
        tracker.options.clearFilter()
        await tracker.refresh()
        #expect(tracker.missingProjects.isEmpty)
    }

    // MARK: Saving the open view

    @Test func theOpenViewIsSavedInOneStepUnderAFreeName() async throws {
        let work = try await bed.project("Work", "WORK")
        try await bed.task("Fire", in: "WORK", priority: .urgent)
        try await bed.task("Report", in: "WORK")
        try await bed.task("Other fire", priority: .urgent)
        tracker.open(.project(work.id))
        await addPriority("urgent")
        tracker.switchLayout()
        await tracker.refresh()
        let shown = tracker.outline
        tracker.rememberScroll(40, of: tracker.place)

        await tracker.saveView()
        let view = try #require(tracker.savedView)
        #expect(view.name == "Work")
        #expect(tracker.outline == shown)
        #expect(tracker.scrollOffset() == 40)
        #expect(!tracker.hasUnsavedViewChanges)

        tracker.open(.project(work.id))
        await tracker.saveView()
        #expect(tracker.savedView?.name == "Work 2")
        tracker.open(.today)
        await tracker.saveView(named: "Work")
        #expect(tracker.view == .today)
        #expect(tracker.errorMessage == "There is already a Saved view named “Work”.")
    }

    @Test func todayCanBeSaved() async throws {
        try await bed.task("Pay rent", deadline: .december(14))
        try await bed.task("Some day")
        await tracker.refresh()
        await tracker.saveView(named: "My day")
        #expect(tracker.savedView?.name == "My day")
        #expect(tracker.outline == ["Due today: Pay rent"])
    }

    // MARK: Unsaved changes

    @Test func changesStayOnTheDeviceAndSurviveARestart() async throws {
        let view = try await bed.commands.view("Hot", Self.urgent)
        await open(view)
        #expect(!tracker.hasUnsavedViewChanges)
        tracker.options.toggle(.taskKey)  // Changes no Task, only what rows show.
        #expect(tracker.hasUnsavedViewChanges)
        #expect(try await bed.commands.views() == [view])

        let restarted = TrackerModel(commands: bed.commands, unsavedViews: unsaved)
        restarted.open(.saved(view.id))
        await restarted.refresh()
        #expect(restarted.hasUnsavedViewChanges)
        #expect(!restarted.options.settings.shows(.taskKey))
        restarted.options.toggle(.taskKey)
        #expect(!restarted.hasUnsavedViewChanges)
        #expect(unsaved.load().isEmpty)
    }

    @Test func goingBackToWhatIsSavedIsNoChange() async throws {
        var settings = ViewSettings(
            query: ViewQuery(ordering: .manual, closed: .week, showsEmptyGroups: true), layout: .board)
        settings.set(.taskKey, isShown: false)
        settings.set(try #require(VisibleProperty(.priority)), isShown: false)
        await open(try await bed.commands.view("Plain", settings))

        for _ in 0..<2 { tracker.switchLayout() }
        for _ in 0..<2 { tracker.options.toggle(.taskKey) }
        await addPriority("low")
        #expect(tracker.hasUnsavedViewChanges)
        tracker.options.clearFilter()
        tracker.options.finishEditing()
        for name in ["Priority", "Manual"] {
            tracker.options.select(ordering: try #require(tracker.options.orderings.first { $0.name == name }))
        }
        #expect(!tracker.hasUnsavedViewChanges)
    }

    @Test func savingAndResetting() async throws {
        let view = try await bed.commands.view("Hot", Self.urgent)
        await open(view)
        tracker.switchLayout()
        tracker.resetView()
        #expect(tracker.options.layout == .list)
        #expect(!tracker.hasUnsavedViewChanges)

        tracker.switchLayout()
        await tracker.saveViewChanges()
        #expect(!tracker.hasUnsavedViewChanges)
        #expect(try await bed.commands.views().first?.settings.effectiveLayout == .board)
        #expect(tracker.options.layout == .board)
        try await bed.commands.execute(UndoLastChange(), as: .user)
        await tracker.refresh()
        #expect(tracker.options.layout == .list)
    }

    @Test func savingChangesAsANewViewLeavesTheOldOneAsItWasSaved() async throws {
        let view = try await bed.commands.view("Hot", Self.urgent)
        await open(view)
        tracker.switchLayout()
        await tracker.saveView()
        #expect(tracker.savedView?.name == "Hot 2")
        #expect(tracker.options.layout == .board)
        await open(view)
        #expect(tracker.options.layout == .list)
        #expect(!tracker.hasUnsavedViewChanges)
    }

    // MARK: Another device

    @Test func aChangeFromElsewhereShowsWhenThereAreNoOwnOnes() async throws {
        let view = try await bed.commands.view("Hot", Self.urgent)
        await open(view)
        try await bed.commands.edit("Hot", name: "Now", settings: ViewSettings(layout: .board))
        await tracker.refresh()
        #expect(tracker.savedView?.name == "Now")
        #expect(tracker.options.layout == .board)
        #expect(!tracker.hasUnsavedViewChanges)
    }

    @Test func ownChangesStayWhenTheViewChangesElsewhereAndTheModelSaysSo() async throws {
        let view = try await bed.commands.view("Hot", Self.urgent)
        await open(view)
        tracker.switchLayout()
        #expect(!tracker.savedViewChangedMeanwhile)
        try await bed.commands.edit("Hot", settings: ViewSettings(query: ViewQuery(grouping: .project)))
        await tracker.refresh()
        #expect(tracker.options.layout == .board)
        #expect(tracker.savedViewChangedMeanwhile)

        tracker.resetView()
        #expect(tracker.options.settings.query == ViewQuery(grouping: .project))
        #expect(!tracker.savedViewChangedMeanwhile)
    }

    @Test func renamingElsewhereIsNoConflict() async throws {
        await open(try await bed.commands.view("Hot", Self.urgent))
        tracker.switchLayout()
        try await bed.commands.edit("Hot", name: "Now", isPinned: true)
        await tracker.refresh()
        #expect(tracker.hasUnsavedViewChanges)
        #expect(!tracker.savedViewChangedMeanwhile)
    }

    @Test func todayOpensWhenTheViewIsDeletedElsewhereAndItsChangesWaitForItsReturn() async throws {
        let view = try await bed.commands.view("Hot", Self.urgent)
        await open(view)
        tracker.switchLayout()
        try await bed.commands.execute(DeleteSavedView(view: "Hot"), as: .user)
        await tracker.refresh()
        #expect(tracker.view == .today)
        #expect(tracker.errorMessage == "The Saved view “Hot” no longer exists.")

        try await bed.commands.execute(UndoLastChange(), as: .user)
        await tracker.refresh()
        await open(view)
        #expect(tracker.hasUnsavedViewChanges)
        #expect(tracker.options.layout == .board)
    }

    // MARK: Changing views

    @Test func theSidebarChangesViews() async throws {
        for name in ["A", "B", "C"] { try await bed.commands.view(name) }
        await tracker.refresh()
        let views = tracker.savedViews
        await tracker.setPinned(true, for: views[1].id)
        await tracker.setPinned(true, for: views[2].id)
        #expect(tracker.pinnedViews.map(\.name) == ["B", "C"])
        await tracker.moveSavedView(views[2].id, before: views[1].id)
        #expect(tracker.pinnedViews.map(\.name) == ["C", "B"])
        await tracker.moveSavedView(views[2].id, after: views[1].id)
        #expect(tracker.pinnedViews.map(\.name) == ["B", "C"])

        _ = try await bed.commands.execute(
            EditSavedView(view: views[0].id.uuidString, name: "First", icon: .star), as: .user)
        await tracker.refresh()
        #expect(tracker.savedViews.last?.name == "First")
        #expect(tracker.savedViews.last?.icon == .star)
        await tracker.duplicateSavedView(views[0].id)
        #expect(tracker.savedView?.name == "First 2")
        await tracker.deleteSavedView(try #require(tracker.savedView).id)
        #expect(tracker.view == .today)
        #expect(tracker.errorMessage == nil)
        #expect(tracker.savedViews.map(\.name) == ["B", "C", "First"])
    }

    // MARK: Creating a Task

    @Test func aNewTaskGetsWhatTheFilterAsksFor() async throws {
        let work = try await bed.project("Work", "WORK")
        try await bed.commands.label("Bug")
        let conditions = [
            TaskCondition(.project, .isOneOf, [work.key]), TaskCondition(.priority, .isOneOf, ["high"]),
            TaskCondition(.label, .includesAny, ["Bug"]), TaskCondition(.agent, .isOneOf, ["Claude"])
        ]
        await open(try await bed.commands.view("Bugs", ViewSettings(query: ViewQuery(
            filter: TaskFilter(conditions: conditions)))))
        try await create("Crash")
        #expect(tracker.groups.flatMap(\.tasks).map(\.key.description) == ["WORK-1"])
    }

    @Test func aNewTaskGetsNothingFromAFilterWithAChoice() async throws {
        await open(try await bed.commands.view("Some", ViewSettings(query: ViewQuery(
            filter: TaskFilter(match: .any, conditions: [
                TaskCondition(.priority, .isOneOf, ["high"]), TaskCondition(.priority, .hasNone)
            ])))))
        try await create("Plain")
        #expect(tracker.groups.flatMap(\.tasks).map(\.priority) == [nil])

        await open(try await bed.commands.view("Either", ViewSettings(query: ViewQuery(
            filter: TaskFilter(conditions: [TaskCondition(.priority, .isNot, ["high"])]), grouping: .status))))
        try await create("Other")
        #expect(tracker.groups.flatMap(\.tasks).map(\.priority) == [nil, nil])
    }

    private func create(_ title: String) async throws {
        _ = try await bed.commands.execute(
            CreateTasks([NewTask(title: title, fields: tracker.newTaskFields())]), as: .user)
        await tracker.refresh()
    }

    private func open(_ view: SavedView) async {
        tracker.open(.saved(view.id))
        await tracker.refresh()
    }

    private func addPriority(_ value: String) async {
        await tracker.options.load()
        guard let id = tracker.options.addCondition(on: .priority) else { return }
        tracker.options.toggle(value, for: id)
        tracker.options.finishEditing()
    }
}

/// Unsaved changes in the preferences of the device.
struct UnsavedViewStoreTests {
    @Test func changesAreKeptInThePreferences() throws {
        let suite = "unsaved-views-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let changes = [UUID(): UnsavedViewChanges(settings: ViewSettings(layout: .board), base: ViewSettings())]

        UserDefaultsUnsavedViewStore(defaults: defaults).save(changes)
        #expect(UserDefaultsUnsavedViewStore(defaults: defaults).load() == changes)
        UserDefaultsUnsavedViewStore(defaults: defaults).save([:])
        #expect(UserDefaultsUnsavedViewStore(defaults: defaults).load().isEmpty)
    }
}
