import Foundation
import OrganaiserCore
import Testing

/// Data from the version in which a Status had a role instead of a Status category.
struct StatusMigrationTests {
    @Test func oldStatusesGetTheirCategoryAndCanceledAppears() async throws {
        let commands = makeCommandLayer(store: InMemoryTrackerStore(records: try OldTrackerData.records()))

        let statuses = try await commands.execute(ListStatuses(), as: .user)

        #expect(statuses.map(\.name) == ["Backlog", "To Do", "In Progress", "On Hold", "Done", "Canceled"])
        #expect(statuses.map(\.category) == [.backlog, .unstarted, .started, .started, .completed, .canceled])
        #expect(statuses.dropLast().map(\.id) == (1...5).map(OldTrackerData.id))
    }

    @Test func theCategoryComesFromTheRoleAndTheDefaultToDoNotFromTheName() async throws {
        let old = try OldTrackerData.records([
            OldTrackerData.status(1, "Inbox", position: 0, role: "backlog"),
            OldTrackerData.status(2, "Next", position: 1),
            OldTrackerData.status(77, "Todo later", position: 2),
            OldTrackerData.status(5, "Shipped", position: 3, role: "done")
        ])
        let commands = makeCommandLayer(store: InMemoryTrackerStore(records: old))

        let statuses = try await commands.execute(ListStatuses(), as: .user)

        #expect(statuses.map(\.name) == ["Inbox", "Next", "Todo later", "Shipped", "Canceled"])
        #expect(statuses.map(\.category) == [.backlog, .unstarted, .started, .completed, .canceled])
    }

    @Test func aCategoryWithoutAStatusGetsItsDefaultOne() async throws {
        let old = try OldTrackerData.records([OldTrackerData.backlog, OldTrackerData.done])
        let commands = makeCommandLayer(store: InMemoryTrackerStore(records: old))

        let statuses = try await commands.execute(ListStatuses(), as: .user)

        #expect(statuses.map(\.name) == ["Backlog", "To Do", "In Progress", "Done", "Canceled"])
    }

    @Test func anAddedStatusDoesNotTakeANameThatIsInUse() async throws {
        let old = try OldTrackerData.records(
            OldTrackerData.statuses + [OldTrackerData.status(77, "canceled", position: 9)])
        let commands = makeCommandLayer(store: InMemoryTrackerStore(records: old))

        let statuses = try await commands.execute(ListStatuses(), as: .user)

        #expect(statuses.map(\.name)
            == ["Backlog", "To Do", "In Progress", "On Hold", "canceled", "Done", "Canceled 2"])
    }

    @Test func tasksStayInTheirStatusesAndNothingIsLogged() async throws {
        let doneAt = Date(timeIntervalSince1970: 1_799_999_000)
        let tasks = [
            OldTrackerData.task(1, "Paused", in: 4), OldTrackerData.task(2, "Finished", in: 5, doneAt: doneAt)
        ]
        let store = InMemoryTrackerStore(records: try OldTrackerData.records() + tasks.map { .task($0) })
        let commands = makeCommandLayer(store: store)

        let board = try await commands.execute(ListTasks(.board()), as: .user)

        #expect(board.column(OldTrackerData.id(4))?.tasks == [tasks[0]])
        #expect(board.column(OldTrackerData.id(5))?.tasks == [tasks[1]])
        #expect(try await commands.execute(ListActivityLog(), as: .user).isEmpty)
    }

    @Test func migratingAgainChangesNothing() async throws {
        let store = InMemoryTrackerStore(records: try OldTrackerData.records())
        let once = try await makeCommandLayer(store: store).execute(ListStatuses(), as: .user)
        let stored = Set(try await store.load())

        let twice = try await makeCommandLayer(store: store).execute(ListStatuses(), as: .user)

        #expect(twice == once)
        #expect(Set(try await store.load()) == stored)
    }

    // MARK: Two devices

    @Test func twoDevicesThatMigrateSeparatelyEndUpTheSame() async throws {
        let mac = Device(records: try OldTrackerData.records())
        let iPhone = Device(records: try OldTrackerData.records())
        let onMac = try await mac.commands.execute(ListStatuses(), as: .user)
        let onIPhone = try await iPhone.commands.execute(ListStatuses(), as: .user)
        #expect(onMac == onIPhone)

        await mac.store.receiveRemote(try OldTrackerData.records().map { .save($0) })
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }
        try await mac.waitForUpdate { await deliver(from: iPhone, to: mac) }

        #expect(try await mac.commands.execute(ListStatuses(), as: .user) == onMac)
        #expect(try await iPhone.commands.execute(ListStatuses(), as: .user) == onMac)
    }

    @Test func aDeviceThatMigratesLaterDoesNotBringBackACanceledStatusTheUserReplaced() async throws {
        let mac = Device(records: try OldTrackerData.records())
        await mac.store.receiveRemote(try OldTrackerData.records().map { .save($0) })
        let canceled = try #require(try await mac.commands.execute(ListStatuses(), as: .user).last)
        _ = try await mac.commands.execute(CreateStatus(name: "Dropped", category: .canceled), as: .user)
        try await mac.commands.execute(DeleteStatus(statusID: canceled.id), as: .user)
        let iPhone = Device(records: try OldTrackerData.records())
        #expect(try await iPhone.commands.execute(ListStatuses(), as: .user).last?.name == "Canceled")

        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        let names = try await iPhone.commands.execute(ListStatuses(), as: .user).map(\.name)
        #expect(names == ["Backlog", "To Do", "In Progress", "On Hold", "Done", "Dropped"])
    }

    @Test func anOldStatusThatArrivesLaterIsMigratedToo() async throws {
        let device = Device(records: try OldTrackerData.records())
        _ = try await device.board()
        let review = try OldTrackerData.records([OldTrackerData.status(77, "Review", position: 7)])

        try await device.waitForUpdate { await device.store.receiveRemote(review.map { .save($0) }) }

        let statuses = try await device.commands.execute(ListStatuses(), as: .user)
        #expect(statuses.first { $0.name == "Review" }?.category == .started)
    }

    // MARK: Undo

    @Test func aChangeFromBeforeTheMigrationCanBeUndone() async throws {
        let entry = try OldTrackerData.entry("rename_status", [
            (OldTrackerData.status(5, "Finished", position: 4, role: "done"), OldTrackerData.done)
        ])
        let commands = try commandsAfterMigration(of: OldTrackerData.statuses, entry: entry)

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        let restored = try #require(
            try await commands.execute(ListStatuses(), as: .user).first { $0.id == OldTrackerData.id(5) })
        #expect(restored.name == "Finished")
        #expect(restored.category == .completed)
    }

    @Test func anOldChangeIsNotUndoneAfterAnActorChangedTheCategory() async throws {
        let entry = try OldTrackerData.entry("rename_status", [
            (OldTrackerData.status(4, "Paused", position: 3), OldTrackerData.onHold)
        ])
        let commands = try commandsAfterMigration(of: OldTrackerData.statuses, entry: entry)
        _ = try await commands.execute(
            SetStatusCategory(statusID: OldTrackerData.id(4), category: .unstarted), as: .user)

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(UndoChange(entryID: entry.id), as: .user)
        }

        #expect(error?.localizedDescription.contains("was changed afterwards") == true)
    }

    @Test func undoingAnOldDeletionReplacesTheStatusTheMigrationAdded() async throws {
        // To Do was deleted before the migration, so the migration added the default one, with the same id.
        let deleted = OldTrackerData.status(2, "Next", position: 1)
        let entry = try OldTrackerData.entry("delete_status", [(deleted, nil)])
        let left = OldTrackerData.statuses.filter { $0 != OldTrackerData.toDo }
        let commands = try commandsAfterMigration(of: left, entry: entry)
        #expect(try await commands.execute(ListStatuses(), as: .user)[1].name == "To Do")

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        #expect(try await commands.execute(ListStatuses(), as: .user)[1].name == "Next")
    }

    @Test func undoingTheCreationOfTheOnlyStatusInACategoryLeavesTheDefaultOne() async throws {
        let review = OldTrackerData.status(77, "Review", position: 2)
        let entry = try OldTrackerData.entry("create_status", [(nil, review)])
        let commands = try commandsAfterMigration(
            of: [OldTrackerData.backlog, OldTrackerData.toDo, review, OldTrackerData.done], entry: entry)

        try await commands.execute(UndoChange(entryID: entry.id), as: .user)

        let names = try await commands.execute(ListStatuses(), as: .user).map(\.name)
        #expect(names == ["Backlog", "To Do", "In Progress", "Done", "Canceled"])
    }

    private func commandsAfterMigration(of statuses: [String], entry: ActivityEntry) throws -> CommandLayer {
        let records = try OldTrackerData.records(statuses) + [.activityEntry(entry)]
        return makeCommandLayer(store: InMemoryTrackerStore(records: records))
    }
}
