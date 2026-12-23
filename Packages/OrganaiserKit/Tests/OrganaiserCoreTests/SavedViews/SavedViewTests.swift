import Foundation
import OrganaiserCore
import Testing

/// Making, changing and running Saved views.
struct SavedViewTests {
    private let bed = ViewTestbed()
    private var commands: CommandLayer { bed.commands }

    private static let urgent = ViewSettings(
        query: ViewQuery(
            filter: TaskFilter(conditions: [TaskCondition(.priority, .isOneOf, ["urgent"])]), grouping: .project),
        layout: .board)

    @Test func aSavedViewKeepsItsNameIconAndSettings() async throws {
        let view = try await commands.view(" Hot ", Self.urgent, icon: .flame)

        #expect(view.name == "Hot")
        #expect(view.icon == .flame)
        #expect(!view.isPinned)
        #expect(view.settings == Self.urgent)
        #expect(try await commands.views() == [view])
    }

    @Test func namesAreUniqueInAnyCaseAndNotEmpty() async throws {
        try await commands.view("Work")
        try await commands.view("Home")

        for name in ["work", "  "] {
            #expect(await commandError { try await commands.view(name) }?.field == "name")
            #expect(await commandError { try await commands.edit("Home", name: name) }?.field == "name")
        }
        // Changing the case of its own name is fine.
        #expect(try await commands.edit("work", name: "WORK").name == "WORK")
    }

    @Test func editingChangesOnlyWhatIsGiven() async throws {
        let view = try await commands.view("Hot", Self.urgent)

        #expect(try await commands.edit("Hot", name: "Now").settings == view.settings)
        #expect(try await commands.edit("Now", icon: .star).name == "Now")
        let edited = try await commands.edit(view.id.uuidString, settings: ViewSettings())
        #expect(edited.icon == .star)
        #expect(edited.settings == ViewSettings())
        #expect(await commandError { try await commands.edit("Nope", name: "X") }?.field == "view")
    }

    @Test func aCopyHasTheSameSettingsAndAFreeName() async throws {
        let view = try await commands.view("Hot", Self.urgent, icon: .flame, isPinned: true)

        let copy = try await commands.execute(DuplicateSavedView(view: "hot"), as: .user)
        let named = try await commands.execute(DuplicateSavedView(view: "Hot", name: "Cold"), as: .user)

        #expect(copy.id != view.id)
        #expect([copy.name, named.name] == ["Hot 2", "Cold"])
        #expect(copy.icon == .flame)
        #expect(copy.settings == view.settings)
        #expect(!copy.isPinned)
    }

    @Test func aDeletedViewComesBackWithUndoUnlessItsNameIsTaken() async throws {
        let view = try await commands.view("Hot", Self.urgent)
        try await commands.execute(DeleteSavedView(view: "Hot"), as: .user)
        #expect(try await commands.views().isEmpty)
        try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await commands.views() == [view])

        try await commands.execute(DeleteSavedView(view: "Hot"), as: .user)
        let deletion = try await commands.lastEntry()
        try await commands.view("hot")
        let error = await commandError { try await commands.execute(UndoChange(entryID: deletion.id), as: .user) }
        #expect(error?.localizedDescription
            == "This change can no longer be undone: two Saved views would be named “Hot”.")
    }

    // MARK: Order

    @Test func pinnedViewsComeFirstAndANewlyPinnedOneIsTheirLast() async throws {
        for name in ["A", "B", "C", "D"] { try await commands.view(name) }
        #expect(try await commands.outline() == ["A", "B", "C", "D"])

        try await commands.edit("D", isPinned: true)
        try await commands.edit("B", isPinned: true)
        #expect(try await commands.outline() == ["D*", "B*", "A", "C"])
        try await commands.edit("D", isPinned: false)
        #expect(try await commands.outline() == ["B*", "A", "C", "D"])
    }

    @Test func aViewMovesNextToAnother() async throws {
        for name in ["A", "B", "C", "D"] { try await commands.view(name) }

        try await commands.move("D", before: "A")
        #expect(try await commands.outline() == ["D", "A", "B", "C"])
        try await commands.move("D", after: "A")
        #expect(try await commands.outline() == ["A", "D", "B", "C"])
        try await commands.move("A", after: "C")
        #expect(try await commands.outline() == ["D", "B", "C", "A"])
        for _ in 0..<20 {
            try await commands.move("A", before: "B")
            try await commands.move("C", before: "B")
        }
        #expect(try await commands.outline() == ["D", "A", "C", "B"])

        let last = try await commands.lastEntry()
        try await commands.move("C", after: "A")
        #expect(try await commands.lastEntry() == last)  // It is there already.
    }

    @Test func movingNextToAPinnedViewPinsAndTheOtherWayRound() async throws {
        for name in ["A", "B"] { try await commands.view(name, isPinned: true) }
        for name in ["C", "D"] { try await commands.view(name) }

        try await commands.move("D", after: "A")
        #expect(try await commands.outline() == ["A*", "D*", "B*", "C"])
        try await commands.move("A", before: "C")
        #expect(try await commands.outline() == ["D*", "B*", "A", "C"])
    }

    @Test func aMoveNeedsOneOtherView() async throws {
        for name in ["A", "B", "C"] { try await commands.view(name) }
        #expect(await commandError { try await commands.move("A") }?.field == "after")
        #expect(await commandError { try await commands.move("A", after: "B", before: "C") }?.field == "after")
        #expect(await commandError { try await commands.move("A", after: "A") }?.field == "after")
        #expect(await commandError { try await commands.move("A", before: "a") }?.field == "before")
    }

    // MARK: The Activity log

    @Test func theActivityLogSaysWhatHappened() async throws {
        try await commands.view("Hot")
        try await commands.view("Cold")
        var words = [try await commands.lastEntry().summary]
        func note(_ change: () async throws -> Void) async throws {
            try await change()
            words.append(try await commands.lastEntry().summary)
        }
        try await note { try await commands.edit("Hot", name: "Now") }
        try await note { try await commands.edit("Now", isPinned: true) }
        try await note { try await commands.edit("Now", isPinned: false) }
        try await note { try await commands.move("Now", before: "Cold") }
        try await note { try await commands.edit("Now", settings: Self.urgent) }
        try await note { try await commands.execute(DeleteSavedView(view: "Now"), as: .user) }

        #expect(words == [
            "Created Saved view “Cold”", "Renamed Saved view “Hot” to “Now”", "Pinned Saved view “Now”",
            "Unpinned Saved view “Now”", "Reordered Saved view “Now”", "Changed Saved view “Now”",
            "Removed Saved view “Now”"
        ])
    }

    // MARK: Running one

    @Test func aViewRunsByNameOrID() async throws {
        try await bed.task("Fire", priority: .urgent)
        try await bed.task("Later", priority: .low)
        let view = try await commands.view("Hot", Self.urgent)

        for reference in ["hot", view.id.uuidString] {
            let result = try await commands.execute(ListSavedViewTasks(view: reference), as: .user)
            #expect(result.groups.flatMap(\.tasks).map(\.title) == ["Fire"])
            #expect(result.missingProjects.isEmpty)
        }
        #expect(await commandError {
            try await commands.execute(ListSavedViewTasks(view: "cold"), as: .user)
        }?.localizedDescription == "There is no Saved view “cold”. The Saved views are “Hot”.")
    }

    @Test func aViewWhoseProjectIsInTrashOrGoneStillRunsAndSaysSo() async throws {
        let work = try await bed.project("Work", "WORK")
        let home = try await bed.project("Home", "HOME")
        try await bed.task("Report", in: "WORK")
        try await bed.task("Dishes", in: "HOME")
        let both = [work, home].map(\.id.uuidString)
        try await commands.view("Both", ViewSettings(query: ViewQuery(
            filter: TaskFilter(conditions: [TaskCondition(.project, .isOneOf, both)]))))
        func run() async throws -> ViewResult {
            try await commands.execute(ListSavedViewTasks(view: "Both"), as: .user)
        }
        #expect(try await run().missingProjects.isEmpty)

        _ = try await commands.execute(DeleteProject(projectKey: "WORK"), as: .user)
        var result = try await run()
        #expect(result.groups.flatMap(\.tasks).map(\.title) == ["Dishes"])
        #expect(result.missingProjects.map(\.text) == ["Project WORK “Work” is in Trash."])

        _ = try await commands.execute(EmptyTrash(), as: .user)
        result = try await run()
        #expect(result.count == 1)
        #expect(result.missingProjects == [MissingProject(id: work.id)])
        #expect(result.missingProjects.map(\.text) == ["A Project of this view no longer exists."])
    }

    @Test func leavingOutAMissingProjectIsNoProblem() async throws {
        let filter = TaskFilter(groups: [TaskFilter(conditions: [
            TaskCondition(.project, .isNot, [UUID().uuidString])
        ])])
        #expect(try await bed.view(ViewQuery(filter: filter)).missingProjects.isEmpty)
    }

    // MARK: Settings

    @Test func namesInTheFilterAreStoredAsIDsSoRenamingBreaksNothing() async throws {
        let work = try await bed.project("Work", "WORK")
        let bug = try await commands.label("Bug")
        try await commands.view("Bugs", ViewSettings(query: ViewQuery(filter: TaskFilter(
            conditions: [TaskCondition(.project, .isOneOf, ["work"]), TaskCondition(.priority, .isNot, ["low"])],
            groups: [TaskFilter(conditions: [TaskCondition(.label, .includesAny, ["bug"])])]))))

        let filter = try #require(try await commands.views().first?.settings.query.filter)
        #expect(filter.conditions?.map(\.values) == [[work.id.uuidString], ["low"]])
        #expect(filter.groups?.first?.conditions?.first?.values == [bug.id.uuidString])
    }

    @Test func aNameThatStandsForSeveralLabelsStaysWhenAllAreNeeded() async throws {
        let commands = try await CommandLayer.withLabels(commands)
        _ = try await commands.execute(CreateTask(title: "Logo", projectKey: "ORG", labels: ["Design"]), as: .user)
        let view = try await commands.view("Design", ViewSettings(query: ViewQuery(filter: TaskFilter(
            conditions: [TaskCondition(.label, .includesAll, ["Design"])]))))

        #expect(view.settings.query.filter?.conditions?.first?.values == ["Design"])
        #expect(try await commands.execute(ListSavedViewTasks(view: "Design"), as: .user).count == 1)
    }

    @Test(arguments: [
        #"{"query":{"grouping":"mood"}}"#, #"{"query":{"subgrouping":"status"}}"#, #"{"layout":"kanban"}"#,
        #"{"shownProperties":["smell"]}"#,
        #"{"query":{"filter":{"conditions":[{"property":"project","operator":"is","values":["NOPE"]}]}}}"#
    ])
    func settingsThatCannotBeShownAreRefused(json: String) async throws {
        let settings = try JSONDecoder().decode(ViewSettings.self, from: Data(json.utf8))
        try await commands.view("Fine")

        #expect(await commandError { try await commands.view("Broken", settings) } != nil)
        #expect(await commandError { try await commands.edit("Fine", settings: settings) } != nil)
    }

    /// What a later version of the app stored survives every change made here, also of the settings.
    @Test func settingsOfALaterVersionSurviveASaveHere() async throws {
        let json = #"{"density":2,"layout":"timeline","query":{"grouping":"mood","snoozed":true}}"#
        let later = try JSONDecoder().decode(ViewSettings.self, from: Data(json.utf8))
        let stored = SavedView(id: UUID(), name: "Later", settings: later, position: "V", createdAt: .distantPast)
        let store = InMemoryTrackerStore(records: [.savedView(stored)])
        let commands = makeCommandLayer(store: store)

        try await commands.edit("Later", name: "Now", isPinned: true)
        #expect(try await commands.views().first?.settings == later)
        var changed = later
        changed.query.ordering = ViewQuery(ordering: .priority).ordering
        try await commands.edit("Now", settings: changed)

        let saved = try #require(try await makeCommandLayer(store: store).views().first)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(String(bytes: try encoder.encode(saved.settings), encoding: .utf8) == #"""
            {"density":2,"layout":"timeline","query":{"grouping":"mood","ordering":"priority","snoozed":true}}
            """#)
    }
}
