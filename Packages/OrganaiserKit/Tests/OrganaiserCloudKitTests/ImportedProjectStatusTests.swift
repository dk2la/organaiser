import CloudKit
import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore
import Testing

/// The local file of a build from before Projects had their own Statuses is imported and meets iCloud.
struct ImportedProjectStatusTests {
    private let folder = SyncFolder()
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let project = Project(
        id: UUID(), name: "Work", key: "WORK", createdAt: Date(timeIntervalSince1970: 1_700_000_000))
    private let review = UUID()

    /// iCloud got the same records from another Mac, which migrated and changed the set of WORK: On Hold is
    /// deleted, To Do renamed, Testing added.
    @Test(arguments: [false, true], [false, true])
    func theStatusesOfAProjectInICloudWinOverTheMigratedImport(
        inBatches: Bool, restartsBeforeTheFetch: Bool
    ) async throws {
        defer { folder.remove() }
        try writeOldFile()
        let iCloud = InMemoryTrackerStore(records: try oldRecords())
        let other = CommandLayer(store: iCloud, clock: FixedWallClock(now: start))
        try await other.execute(DeleteStatus(statusID: try await status("On Hold", other).id), as: .user)
        _ = try await other.execute(
            RenameStatus(statusID: try await status("To Do", other).id, name: "Next"), as: .user)
        _ = try await other.execute(
            CreateStatus(name: "Testing", category: .started, projectKey: "WORK"), as: .user)
        var (mac, store) = folder.appWithSync()
        #expect(try await tasksByStatus(mac) == ["To Do": ["Plan"], "On Hold": ["Paused"], "Review": ["Read"]])
        if restartsBeforeTheFetch {
            (mac, store) = folder.appWithSync()
            _ = try await tasksByStatus(mac)
        }

        // Tasks before their Statuses.
        let records = try await iCloud.load().sorted { $0.id.kind.rawValue > $1.id.kind.rawValue }
        if inBatches {
            try await fetch(Array(records.prefix(records.count / 2)), isComplete: false, to: store, of: mac)
            try await fetch(Array(records.suffix(from: records.count / 2)), to: store, of: mac)
        } else {
            try await fetch(records, to: store, of: mac)
        }
        try await store.fetch([])

        for app in [mac, folder.appWithSync().commands] {
            #expect(try await statusNames(app)
                == ["Backlog", "Next", "In Progress", "Review", "Testing", "Done", "Canceled"])
            #expect(try await tasksByStatus(app)
                == ["Next": ["Plan"], "In Progress": ["Paused"], "Review": ["Read"]])
        }
        // Nothing older than what iCloud has goes up.
        #expect(Set(records).isSuperset(of: try await store.recordsToUpload().filter { $0.id.kind != .taskKeyCounter }))
    }

    /// Only an earlier version used iCloud: it has the shared set, changed since the file was written.
    @Test(arguments: [false, true])
    func aProjectGetsCopiesOfTheSharedStatusesICloudHas(restartsBeforeTheFetch: Bool) async throws {
        defer { folder.remove() }
        try writeOldFile()
        var (mac, store) = folder.appWithSync()
        _ = try await tasksByStatus(mac)
        if restartsBeforeTheFetch {
            (mac, store) = folder.appWithSync()
            _ = try await tasksByStatus(mac)
        }
        var renamed = oldStatuses
        renamed[1].name = "Next"

        try await fetch(try records(of: renamed) + [.project(project)] + tasks.map { .task($0) }, to: store, of: mac)
        try await store.fetch([])

        let names = ["Backlog", "Next", "In Progress", "On Hold", "Review", "Done", "Canceled"]
        for app in [mac, folder.appWithSync().commands] {
            #expect(try await statusNames(app) == names)
            #expect(try await tasksByStatus(app) == ["Next": ["Plan"], "On Hold": ["Paused"], "Review": ["Read"]])
        }
        let uploads = try await store.recordsToUpload().compactMap { record -> String? in
            guard case .status(let status) = record, status.projectID == project.id else { return nil }
            return status.name
        }
        #expect(Set(uploads) == Set(names))
    }

    @Test func theImportedProjectUploadsItsStatusesWhenICloudIsEmpty() async throws {
        defer { folder.remove() }
        try writeOldFile()
        let (mac, store) = folder.appWithSync()
        _ = try await mac.execute(
            RenameStatus(statusID: try await status("On Hold", mac).id, name: "Paused"), as: .user)

        // Renaming saved the set, so this fetch already settles it.
        try await store.fetch([])

        let uploads = Set(try await store.recordsToUpload())
        #expect(uploads.isSuperset(of: try await mac.execute(ListStatuses(projectKey: "WORK"), as: .user).map {
            .status($0)
        }))
        #expect(try await tasksByStatus(mac)["Paused"] == ["Paused"])
    }

    // MARK: Settling the sets one by one

    @Test func theFirstCompleteFetchJudgesEverySetOnItsOwn() async throws {
        let other = Project(id: UUID(), name: "Home", key: "HOME", createdAt: start)
        let app = CommandLayer(store: InMemoryTrackerStore(), clock: FixedWallClock(now: start))
        _ = try await app.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        let own = try await app.execute(ListStatuses(projectKey: "WORK"), as: .user)
        var file = SyncFile()
        _ = file.store((Status.defaults + own).map { .saveProvisional(.status($0)) })
        // iCloud has a set only for another Project.
        let theirs = Status(id: UUID(), name: "Doing", position: 0, category: .started, projectID: other.id)
        _ = try file.receive(try CloudKitRecordMapper.makeCKRecord(for: .status(theirs)), hasPendingSave: false)

        let settled = file.finishFetch()

        #expect(settled.dropped.isEmpty)
        #expect(settled.pending.count == 10)
    }

    // MARK: Old data

    private struct OldStatus {
        let id: UUID
        var name: String
        var role: String?
    }

    private var oldStatuses: [OldStatus] {
        [
            OldStatus(id: Self.fixedID(1), name: "Backlog", role: "backlog"),
            OldStatus(id: Self.fixedID(2), name: "To Do"), OldStatus(id: Self.fixedID(3), name: "In Progress"),
            OldStatus(id: Self.fixedID(4), name: "On Hold"), OldStatus(id: review, name: "Review"),
            OldStatus(id: Self.fixedID(5), name: "Done", role: "done")
        ]
    }

    private let taskIDs = [UUID(), UUID(), UUID()]

    private var tasks: [Task] {
        zip(taskIDs, [("Plan", Self.fixedID(2)), ("Paused", Self.fixedID(4)), ("Read", review)]).enumerated().map {
            let (index, (id, (title, status))) = $0
            return Task(
                id: id, key: TaskKey(prefix: "WORK", number: index + 1), title: title, statusID: status,
                createdAt: project.createdAt, projectID: project.id)
        }
    }

    private static func fixedID(_ number: Int) -> UUID {
        // swiftlint:disable:next force_unwrapping
        UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number))!
    }

    /// This version cannot write a Status without a category any more, so they go through JSON.
    private func json(of statuses: [OldStatus]) -> [String] {
        statuses.enumerated().map { position, status in
            let role = status.role.map { #","role":"\#($0)""# } ?? ""
            return #"{"status":{"_0":{"id":"\#(status.id)","name":"\#(status.name)","position":\#(position)\#(role)}}}"#
        }
    }

    private func records(of statuses: [OldStatus]) throws -> [TrackerRecord] {
        try json(of: statuses).map { try JSONDecoder().decode(TrackerRecord.self, from: Data($0.utf8)) }
    }

    private func oldRecords() throws -> [TrackerRecord] {
        try records(of: oldStatuses) + [.project(project)] + tasks.map { .task($0) }
    }

    private func writeOldFile() throws {
        let others = try ([.project(project)] + tasks.map { TrackerRecord.task($0) }).map {
            String(bytes: try JSONEncoder().encode($0), encoding: .utf8) ?? ""
        }
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        try Data("[\((json(of: oldStatuses) + others).joined(separator: ","))]".utf8).write(to: folder.localFile)
    }

    // MARK: Reading

    private func status(_ name: String, _ app: CommandLayer) async throws -> Status {
        try #require(try await app.execute(ListStatuses(projectKey: "WORK"), as: .user).first { $0.name == name })
    }

    private func statusNames(_ app: CommandLayer) async throws -> [String] {
        try await app.execute(ListStatuses(projectKey: "WORK"), as: .user).map(\.name)
    }

    private func tasksByStatus(_ app: CommandLayer) async throws -> [String: [String]] {
        let columns = try await app.execute(ListTasks(.board(.project("WORK"))), as: .user).groups
        return Dictionary(uniqueKeysWithValues: columns.filter { !$0.tasks.isEmpty }.map {
            ($0.name, $0.tasks.map(\.title))
        })
    }

    /// Lets a fetch arrive and waits until the app shows it.
    private func fetch(
        _ records: [TrackerRecord], isComplete: Bool = true, to store: EnginelessStore, of app: CommandLayer
    ) async throws {
        var updates = await app.updates().makeAsyncIterator()
        try await store.fetch(records, isComplete: isComplete)
        _ = await updates.next()
    }
}
