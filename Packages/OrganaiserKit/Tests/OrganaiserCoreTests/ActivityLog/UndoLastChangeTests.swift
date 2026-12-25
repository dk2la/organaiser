import Foundation
import OrganaiserCore
import Testing

/// `⌘Z` in the Tracker: undoes the user's own last Tracker change from this device.
struct UndoLastChangeTests {
    private func titles(_ commands: CommandLayer) async throws -> [String] {
        try await commands.execute(ListTasks(.board()), as: .user).groups.flatMap(\.tasks).map(\.title)
    }

    /// The message of the refusal; fails the test when the command does not refuse.
    private func refusal(_ commands: CommandLayer, as actor: Actor = .user) async throws -> String {
        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(UndoLastChange(), as: actor)
        }
        guard case .cannotUndo(let message) = error else {
            Issue.record("Expected cannotUndo, got \(String(describing: error))")
            return ""
        }
        return message
    }

    @Test func itUndoesTheLastChangeAndSaysWhichOneItWas() async throws {
        let commands = makeCommandLayer()
        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        try await commands.execute(RetitleTask(taskID: task.id, title: "Buy oat milk"), as: .user)

        let undone = try await commands.execute(UndoLastChange(), as: .user)

        #expect(undone.commandName == "test_retitle_task")
        #expect(try await titles(commands) == ["Buy milk"])
    }

    @Test func repeatedPressesGoFurtherBackUntilNothingIsLeft() async throws {
        let commands = makeCommandLayer()
        for title in ["One", "Two", "Three"] {
            _ = try await commands.execute(CreateTask(title: title), as: .user)
        }

        try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await titles(commands) == ["One", "Two"])
        try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await titles(commands) == ["One"])
        try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await titles(commands).isEmpty)

        #expect(try await refusal(commands) == "There is no Tracker change of yours on this device left to undo.")
    }

    @Test func aNewChangeAfterAnUndoIsTheNextToBeUndone() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "One"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Two"), as: .user)
        try await commands.execute(UndoLastChange(), as: .user)
        _ = try await commands.execute(CreateTask(title: "Three"), as: .user)

        try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await titles(commands) == ["One"])
        try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await titles(commands).isEmpty)
    }

    @Test func twoQuickPressesUndoTwoChanges() async throws {
        let commands = makeCommandLayer()
        for title in ["One", "Two", "Three"] {
            _ = try await commands.execute(CreateTask(title: title), as: .user)
        }

        async let first = commands.execute(UndoLastChange(), as: .user)
        async let second = commands.execute(UndoLastChange(), as: .user)
        _ = try await (first, second)

        #expect(try await titles(commands) == ["One"])
    }

    @Test func aBulkChangeIsUndoneAsOne() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTasks([NewTask(title: "One"), NewTask(title: "Two")]), as: .user)

        try await commands.execute(UndoLastChange(), as: .user)

        #expect(try await titles(commands).isEmpty)
    }

    @Test func anAgentsLaterChangeIsLeftAlone() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Mine"), as: .user)
        _ = try await commands.execute(CreateTask(title: "By Claude"), as: .agent(name: "Claude"))

        try await commands.execute(UndoLastChange(), as: .user)

        #expect(try await titles(commands) == ["By Claude"])
        #expect(try await refusal(commands).hasPrefix("There is no Tracker change of yours"))
    }

    @Test func anAgentCannotUndoTheUsersLastChange() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Mine"), as: .user)

        let message = try await refusal(commands, as: .agent(name: "Claude"))

        #expect(message.contains("Only the user"))
        #expect(try await titles(commands) == ["Mine"])
    }

    @Test func aChangeThatAnAgentBuiltOnIsRefusedByNameAndTheNextPressGoesFurtherBack() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Earlier"), as: .user)
        let task = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        try await commands.execute(RetitleTask(taskID: task.id, title: "Buy oat milk"), as: .agent(name: "Claude"))

        #expect(try await refusal(commands) == """
            Last change: Created Task T-2 “Buy milk”. \
            This change can no longer be undone: the Task was changed afterwards.
            """)
        #expect(try await titles(commands) == ["Earlier", "Buy oat milk"])

        try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await titles(commands) == ["Buy oat milk"])
    }

    @Test func changesOutsideTheTrackerAreSkipped() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        _ = try await commands.execute(CreateNote(title: "A thought"), as: .user)

        try await commands.execute(UndoLastChange(), as: .user)

        #expect(try await titles(commands).isEmpty)
        #expect(try await commands.execute(ListNotes(), as: .user).count == 1)
    }

    @Test func whatIsWrittenInANoteIsNotUndoneButWhereItIs() async throws {
        let commands = makeCommandLayer()
        let one = try await commands.execute(CreateNote(title: "One"), as: .user)
        let two = try await commands.execute(CreateNote(title: "Two"), as: .user)
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        try await commands.execute(SetNotesProject([one.id, two.id], projectKey: "ORG"), as: .user)
        try await commands.execute(DeleteNotes([one.id, two.id]), as: .user)
        _ = try await commands.execute(EditNote(note: try await commands.execute(
            CreateNote(title: "Three"), as: .user).id, title: "Three", body: "more"), as: .user)

        try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await commands.execute(ListNotes(projectKey: "ORG"), as: .user).count == 2)
        try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await commands.execute(ListNotes(withoutProject: true), as: .user).count == 3)
    }

    @Test func anUndoFromTheActivityLogIsItselfTheLastChange() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "By Claude"), as: .agent(name: "Claude"))
        let entry = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        try await commands.execute(UndoLastChange(), as: .user)

        #expect(try await titles(commands) == ["By Claude"])
    }

    @Test func theActivityLogShowsItAsAnUndo() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        try await commands.execute(UndoLastChange(), as: .user)

        let latest = try #require(try await commands.execute(ListActivityLog(), as: .user).first)
        #expect(latest.actor == .user)
        #expect(latest.summary.hasPrefix("Undo: "))
    }

    @Test func aFailedSaveKeepsTheChangeForTheNextPress() async throws {
        let store = InMemoryTrackerStore()
        let commands = makeCommandLayer(store: store)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        await store.failNextApply(with: CocoaError(.fileWriteOutOfSpace))

        await #expect(throws: CommandError.self) { try await commands.execute(UndoLastChange(), as: .user) }
        #expect(try await titles(commands) == ["Buy milk"])

        try await commands.execute(UndoLastChange(), as: .user)
        #expect(try await titles(commands).isEmpty)
    }

    @Test func theUsersChangeOnAnotherDeviceIsNotUndoneHere() async throws {
        let mac = InMemoryTrackerStore()
        let iPhone = InMemoryTrackerStore()
        _ = try await makeCommandLayer(store: iPhone).execute(CreateTask(title: "On the iPhone"), as: .user)
        await mac.receiveRemote(try await iPhone.load().map { .save($0) })
        let commands = makeCommandLayer(store: mac)
        #expect(try await titles(commands) == ["On the iPhone"])

        _ = try await refusal(commands)
        #expect(try await titles(commands) == ["On the iPhone"])
    }

    @Test func theDeviceRemembersItsChangesAfterARestart() async throws {
        let suite = "OwnChangeStoreTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = InMemoryTrackerStore()
        let clock = FixedWallClock(now: Date(timeIntervalSince1970: 1_800_000_000))
        func launch() -> CommandLayer {
            CommandLayer(store: store, clock: clock, ownChanges: UserDefaultsOwnChangeStore(defaults: defaults))
        }
        _ = try await launch().execute(CreateTask(title: "One"), as: .user)
        _ = try await launch().execute(CreateTask(title: "Two"), as: .user)

        try await launch().execute(UndoLastChange(), as: .user)
        #expect(try await titles(launch()) == ["One"])
        try await launch().execute(UndoLastChange(), as: .user)
        #expect(try await titles(launch()).isEmpty)
    }
}
