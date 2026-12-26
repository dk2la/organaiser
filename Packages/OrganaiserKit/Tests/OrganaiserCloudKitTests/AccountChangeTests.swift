import CloudKit
import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore
import Testing

/// Signing out of iCloud, or using another account, loses nothing that the account never got.
struct AccountChangeTests {
    private let folder = SyncFolder()
    private let iCloudOfA = ICloud()
    private let iCloudOfB = ICloud()

    private func titles(_ app: CommandLayer) async throws -> [String] {
        try await app.execute(ListTasks(.board()), as: .user).groups.flatMap(\.tasks).map(\.title).sorted()
    }

    private func titles(in iCloud: ICloud) async throws -> [String] {
        try await iCloud.records.values.compactMap {
            if case .task(let task) = try CloudKitRecordMapper.trackerRecord(from: $0) { task.title } else { nil }
        }.sorted()
    }

    /// The files next to the sync file with records that were set aside.
    private func setAside() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.url.path(percentEncoded: false))
            .filter { $0.contains("unsent") }
    }

    private func createOldTasks() async throws {
        let old = folder.appWithoutSync()
        for title in ["Old 1", "Old 2"] { _ = try await old.execute(CreateTask(title: title), as: .user) }
    }

    /// `sent`: how many records were uploaded before the network ended.
    @Test(arguments: [0, 3])
    func signingOutBeforeTheImportWasUploadedKeepsEverything(sent: Int) async throws {
        defer { folder.remove() }
        try await createOldTasks()
        let first = folder.appWithSync()
        _ = try await titles(first.commands)
        if sent > 0 {
            try await first.store.fetch(from: iCloudOfA)
            try await first.store.send(to: iCloudOfA, limit: sent)
        }
        _ = try await first.commands.execute(EditTask(task: "T-1", title: "Edited"), as: .user)
        _ = try await first.commands.execute(CreateTask(title: "New"), as: .user)

        try await first.store.signOut(of: "A")
        await first.store.close()

        // The old Tasks belong to no account; what was made since waits for account A.
        let signedOut = folder.appWithSync()
        #expect(try await titles(signedOut.commands) == ["Old 1", "Old 2"])

        try await signedOut.store.signIn(to: "A")
        try await signedOut.store.sync(with: iCloudOfA)
        await signedOut.store.close()

        let everything = ["Edited", "New", "Old 2"]
        let restarted = folder.appWithSync()
        #expect(try await titles(restarted.commands) == everything)
        try await restarted.store.sync(with: iCloudOfA)
        #expect(try await titles(in: iCloudOfA) == everything)
        #expect(try setAside().isEmpty)
        let log = try await restarted.commands.execute(ListActivityLog(), as: .user).map(\.commandName)
        #expect(log.sorted() == ["create_task", "create_task", "create_task", "edit_task"])
    }

    @Test func whatOneAccountNeverGotIsNotGivenToAnother() async throws {
        defer { folder.remove() }
        try await createOldTasks()
        let app = folder.appWithSync()
        _ = try await titles(app.commands)
        try await app.store.sync(with: iCloudOfA)
        _ = try await app.commands.execute(CreateTask(title: "Unsent"), as: .user)

        try await app.store.signOut(of: "A")
        await app.store.close()
        let ofB = folder.appWithSync()
        #expect(try await titles(ofB.commands).isEmpty)
        try await ofB.store.signIn(to: "B")
        try await ofB.store.sync(with: iCloudOfB)
        _ = try await ofB.commands.execute(CreateTask(title: "Of B"), as: .user)
        try await ofB.store.sync(with: iCloudOfB)

        #expect(try await titles(folder.appWithSync().commands) == ["Of B"])
        #expect(try await titles(in: iCloudOfB) == ["Of B"])
        #expect(try setAside().count == 1)

        try await ofB.store.signOut(of: "B")
        try await ofB.store.signIn(to: "A")
        try await ofB.store.sync(with: iCloudOfA)

        #expect(try await titles(folder.appWithSync().commands) == ["Old 1", "Old 2", "Unsent"])
        #expect(try await titles(in: iCloudOfA) == ["Old 1", "Old 2", "Unsent"])
    }

    @Test func aTaskDeletedSinceTheImportStaysDeleted() async throws {
        defer { folder.remove() }
        try await createOldTasks()
        let app = folder.appWithSync()
        _ = try await app.commands.execute(DeleteTask(task: "T-1"), as: .user)
        _ = try await app.commands.execute(EmptyTrash(), as: .user)

        try await app.store.signOut(of: "A")

        #expect(try await titles(folder.appWithSync().commands) == ["Old 2"])
    }

    /// iCloud took the Task, but the app was closed before it heard so. Another device changed it since.
    @Test func iCloudsCopyWinsOverOneThatWasSetAside() async throws {
        defer { folder.remove() }
        try await createOldTasks()
        let app = folder.appWithSync()
        _ = try await titles(app.commands)
        for record in try await app.store.load() {
            guard case .task(var task) = record, task.title == "Old 1" else { continue }
            task.title = "Newer"
            await iCloudOfA.save(try CloudKitRecordMapper.makeCKRecord(for: .task(task)))
        }

        try await app.store.signOut(of: "A")
        try await app.store.signIn(to: "A")
        try await app.store.sync(with: iCloudOfA)

        #expect(try await titles(folder.appWithSync().commands) == ["Newer", "Old 2"])
        #expect(try await titles(in: iCloudOfA) == ["Newer", "Old 2"])
    }

    // MARK: Changes of what iCloud has

    @Test func unsentEditsAndDeletionsComeBackWithTheirLogEntries() async throws {
        defer { folder.remove() }
        let app = folder.appWithSync()
        _ = try await app.commands.execute(CreateTask(title: "Ship"), as: .user)
        _ = try await app.commands.execute(CreateLabel(name: "Bug"), as: .user)
        try await app.store.sync(with: iCloudOfA)
        _ = try await app.commands.execute(EditTask(task: "T-1", title: "Edited"), as: .user)
        _ = try await app.commands.execute(DeleteLabel(label: "Bug"), as: .user)

        try await app.store.signOut(of: "A")
        #expect(try await app.store.load().isEmpty)
        try await app.store.signIn(to: "A")
        try await app.store.sync(with: iCloudOfA)

        #expect(try await titles(in: iCloudOfA) == ["Edited"])
        await app.store.close()
        let restarted = folder.appWithSync().commands
        #expect(try await titles(restarted) == ["Edited"])
        #expect(try await restarted.execute(ListLabels(), as: .user).isEmpty)
        let log = try await restarted.execute(ListActivityLog(), as: .user)
        for name in ["edit_task", "delete_label"] {
            let entry = try #require(log.first { $0.commandName == name })
            try await restarted.execute(UndoChange(entryID: entry.id), as: .user)
        }
        #expect(try await titles(restarted) == ["Ship"])
        #expect(try await restarted.execute(ListLabels(), as: .user).map(\.name) == ["Bug"])
    }

    @Test func whatWasSentDoesNotComeBackOverANewerCopy() async throws {
        defer { folder.remove() }
        let app = folder.appWithSync()
        _ = try await app.commands.execute(CreateTask(title: "Ship"), as: .user)
        try await app.store.sync(with: iCloudOfA)
        let edited = try await app.commands.execute(EditTask(task: "T-1", title: "Edited"), as: .user)
        try await app.store.sync(with: iCloudOfA)
        var newer = edited
        newer.title = "Newer"

        try await app.store.signOut(of: "A")
        await iCloudOfA.save(try CloudKitRecordMapper.makeCKRecord(for: .task(newer)))
        try await app.store.signIn(to: "A")
        try await app.store.sync(with: iCloudOfA)

        #expect(try setAside().isEmpty)
        #expect(try await titles(in: iCloudOfA) == ["Newer"])
    }

    // MARK: Changes while signed out

    /// "Old 1" was changed before the sign-out, and the import had not been uploaded, so it stays visible.
    private func signedOutAfterEditing() async throws -> (commands: CommandLayer, store: EnginelessStore) {
        try await createOldTasks()
        let app = folder.appWithSync()
        _ = try await app.commands.execute(EditTask(task: "T-1", title: "Edited"), as: .user)
        try await app.store.signOut(of: "A")
        await app.store.close()
        return folder.appWithSync()
    }

    @Test func theLaterOfTwoChangesOfTheUserWins() async throws {
        defer { folder.remove() }
        let app = try await signedOutAfterEditing()
        _ = try await app.commands.execute(EditTask(task: "T-1", title: "Later"), as: .user)

        try await app.store.signIn(to: "A")
        try await app.store.sync(with: iCloudOfA)

        #expect(try await titles(in: iCloudOfA) == ["Later", "Old 2"])
    }

    /// What the app saves without an Activity log entry, or by a rule, does not count as a change of the user.
    @Test(arguments: [false, true])
    func aRepairWhileSignedOutDoesNotReplaceAnEdit(byRule: Bool) async throws {
        defer { folder.remove() }
        let app = try await signedOutAfterEditing()
        let repaired = try await app.store.load().compactMap { record -> TrackerRecord? in
            guard case .task(var task) = record, task.title == "Old 1" else { return nil }
            task.priority = .low
            return .task(task)
        }
        let entry = TrackerRecord.activityEntry(ActivityEntry(
            id: UUID(), time: Date(timeIntervalSince1970: 1_800_000_000), actor: .automatic(rule: .gitHub),
            commandName: "edit_task", arguments: "{}", changes: []))
        try await app.store.apply((repaired + (byRule ? [entry] : [])).map { .save($0) })

        try await app.store.signIn(to: "A")
        try await app.store.sync(with: iCloudOfA)

        #expect(try await titles(in: iCloudOfA) == ["Edited", "Old 2"])
    }

    /// `sent`: whether iCloud already has the Task.
    @Test(arguments: [false, true])
    func aTaskDeletedForGoodWhileSignedOutStaysDeleted(sent: Bool) async throws {
        defer { folder.remove() }
        let app = try await signedOutAfterEditing()
        for record in try await app.store.load() where sent && record.id.kind == .task {
            await iCloudOfA.save(try CloudKitRecordMapper.makeCKRecord(for: record))
        }
        _ = try await app.commands.execute(DeleteTask(task: "T-1"), as: .user)
        _ = try await app.commands.execute(EmptyTrash(), as: .user)

        try await app.store.signIn(to: "A")
        try await app.store.sync(with: iCloudOfA)
        await app.store.close()
        let restarted = folder.appWithSync()
        _ = try await restarted.store.load()
        try await restarted.store.sync(with: iCloudOfA)

        #expect(try await titles(folder.appWithSync().commands) == ["Old 2"])
        #expect(try await titles(in: iCloudOfA) == ["Old 2"])
    }

    /// The adapter itself; its engine, which needs a signed app, never starts here.
    @Test func theAppIsToldWhatLeavesAndWhatComesBack() async throws {
        defer { folder.remove() }
        let task = Task(
            id: UUID(), key: TaskKey(prefix: "T", number: 1), title: "New", statusID: Status.defaults[0].id,
            createdAt: Date(timeIntervalSince1970: 1_800_000_000))
        var file = SyncFile()
        _ = file.store([.save(.task(task))])
        try folder.syncFileOnDisk.save(file)
        let store = CloudKitTrackerStore(containerIdentifier: "iCloud.test", disk: folder.syncFileOnDisk) {
            .available
        }
        var changes = await store.remoteChanges().makeAsyncIterator()

        await store.leave(CKRecord.ID(recordName: "A"), isSignOut: true)
        #expect(await changes.next() == RemoteChanges([.delete(TrackerRecord.task(task).id)], isComplete: true))
        await store.enter(CKRecord.ID(recordName: "B"))
        await store.enter(CKRecord.ID(recordName: "A"))

        #expect(await changes.next() == RemoteChanges([.save(.task(task))], isComplete: false))
        #expect(try folder.syncFileOnDisk.load().file.records == file.records)
        #expect(try setAside().isEmpty)
    }

    @Test func aSetAsideFileThatCannotBeRemovedComesBackOnlyOnce() async throws {
        defer { folder.remove() }
        let app = folder.appWithSync()
        _ = try await app.commands.execute(CreateTask(title: "New"), as: .user)
        try await app.store.signOut(of: "A")
        let name = try #require(try setAside().first)
        let copy = try Data(contentsOf: folder.url.appending(path: name))
        try await app.store.signIn(to: "A")
        try await app.store.sync(with: iCloudOfA)
        try copy.write(to: folder.url.appending(path: name))
        await app.store.close()
        let restarted = folder.appWithSync()
        _ = try await restarted.commands.execute(DeleteTask(task: "T-1"), as: .user)
        _ = try await restarted.commands.execute(EmptyTrash(), as: .user)
        try await restarted.store.sync(with: iCloudOfA)

        try await restarted.store.signOut(of: "A")
        try await restarted.store.signIn(to: "A")

        #expect(try await titles(folder.appWithSync().commands).isEmpty)
    }
}

// MARK: - When the file cannot be written

extension AccountChangeTests {
    /// `account`: the one the user signs in to after signing out of A. `isSwitch`: without signing out first.
    @Test(arguments: [("A", false), ("B", false), ("B", true)])
    func withoutSpaceToSetAsideTheDataStaysForItsAccountOnly(account: String, isSwitch: Bool) async throws {
        defer { folder.remove() }
        let app = folder.appWithSync(canSetAside: false)
        _ = try await app.commands.execute(CreateTask(title: "Ship"), as: .user)
        _ = try await app.commands.execute(CreateTask(title: "Other"), as: .user)
        try await app.store.sync(with: iCloudOfA)
        _ = try await app.commands.execute(EditTask(task: "T-1", title: "Edited"), as: .user)
        for record in await iCloudOfA.records.values {
            guard case .task(var task) = try CloudKitRecordMapper.trackerRecord(from: record), task.title == "Other"
            else { continue }
            task.title = "Newer"
            await iCloudOfA.save(try CloudKitRecordMapper.makeCKRecord(for: .task(task)))
        }

        try await app.store.signOut(of: "A", isSwitch: isSwitch)
        #expect(try await titles(folder.appWithSync().commands) == (isSwitch ? [] : ["Edited", "Other"]))
        try await app.store.signIn(to: account)
        let iCloud = account == "A" ? iCloudOfA : iCloudOfB
        try await app.store.sync(with: iCloud)

        let expected = account == "A" ? ["Edited", "Newer"] : []
        #expect(try await titles(in: iCloud) == expected)
        #expect(try await titles(folder.appWithSync().commands) == expected)
        #expect(try await app.store.file().keptFor == nil)
    }

    @Test func whatCouldNotBeSetAsideIsReportedAfterASwitchToo() async throws {
        defer { folder.remove() }
        var file = SyncFile()
        _ = file.store([.save(.status(Status.defaults[0]))])
        try folder.syncFileOnDisk.save(file)
        let store = CloudKitTrackerStore(
            containerIdentifier: "iCloud.test", disk: folder.diskWithoutSpaceToSetAside, accountStatus: { .available })

        await store.leave(CKRecord.ID(recordName: "A"), isSignOut: false)
        await store.enter(CKRecord.ID(recordName: "B"))

        var problems = await store.syncProblems().makeAsyncIterator()
        #expect(try #require(await problems.next()) == .setAside(CocoaError(.fileWriteOutOfSpace)))
        #expect(try folder.syncFileOnDisk.load().file.records.isEmpty)
    }
}
