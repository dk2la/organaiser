import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore

/// An updated Mac filled iCloud, and this device still has the sync file of a build from before Tracker 2.0,
/// which fetched the same records and dropped the fields it did not know.
///
/// WORK has its own Statuses (To Do renamed to Next, and Review) with Plan in Next, Drop canceled and Write in
/// Review; HOME has the default ones plus Garden. Call has no Project.
struct OldBuildWorld {
    let folder = SyncFolder()
    let iCloud = InMemoryTrackerStore()
    let other: CommandLayer

    init() {
        other = CommandLayer(store: iCloud, clock: FixedWallClock(now: Date(timeIntervalSince1970: 1_799_990_000)))
    }

    /// `changes`: what the user did in the old build after its last sync.
    /// `imported`: whether that build brought in the file of the builds that did not sync.
    func writeOldBuildFile(
        imported: Bool = true, changes: (CommandLayer) async throws -> Void = { _ in }
    ) async throws {
        try await fillICloud()
        var file = SyncFile()
        for record in try await iCloud.load() {
            _ = try file.receive(try CloudKitRecordMapper.makeCKRecord(for: record), hasPendingSave: false)
        }
        file.importLocalFile([])
        try save(file)
        try await changes(folder.appWithSync().commands)
        try stripNewFields(imported: imported)
    }

    private func fillICloud() async throws {
        guard try await iCloud.load().isEmpty else { return }
        for (name, key) in [("Work", "WORK"), ("Home", "HOME")] {
            _ = try await other.execute(CreateProject(name: name, key: key), as: .user)
        }
        _ = try await other.execute(
            RenameStatus(statusID: try await status("To Do", other).id, name: "Next"), as: .user)
        let review = try await other.execute(
            CreateStatus(name: "Review", category: .started, projectKey: "WORK"), as: .user)
        _ = try await other.execute(
            CreateStatus(name: "Garden", category: .started, projectKey: "HOME"), as: .user)
        for title in ["Plan", "Drop", "Write"] {
            _ = try await other.execute(CreateTask(title: title, projectKey: "WORK"), as: .user)
        }
        _ = try await other.execute(CreateTask(title: "Call"), as: .user)
        _ = try await other.execute(MoveTask(task: "WORK-1", category: .unstarted), as: .user)
        _ = try await other.execute(MoveTask(task: "WORK-2", category: .canceled), as: .user)
        _ = try await other.execute(MoveTask(task: "WORK-3", statusID: review.id), as: .user)
    }

    private func save(_ file: SyncFile) throws { try folder.syncFileOnDisk.save(file) }

    /// Makes the file on disk one of an old build: this version cannot write one any more.
    private func stripNewFields(imported: Bool) throws {
        let url = folder.syncFileOnDisk.url
        var file = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] ?? [:]
        file["knownFields"] = nil
        file["edits"] = nil
        if !imported { file["hasImportedLocalFile"] = nil }
        file["records"] = Self.withoutNewFields(file["records"] ?? [])
        try JSONSerialization.data(withJSONObject: file).write(to: url)
    }

    private static func withoutNewFields(_ value: Any) -> Any {
        if let list = value as? [Any] { return list.map(withoutNewFields) }
        guard var object = value as? [String: Any] else { return value }
        if let status = object["status"] as? [String: Any], var fields = status["_0"] as? [String: Any] {
            // The old defaults kept the role they had.
            let roles = ["backlog": "00000000-0000-0000-0000-000000000001",
                         "done": "00000000-0000-0000-0000-000000000005"]
            fields["role"] = roles.first { $0.value == fields["id"] as? String }?.key
            fields["category"] = nil
            fields["projectID"] = nil
            object["status"] = ["_0": fields]
        } else if let task = object["task"] as? [String: Any], var fields = task["_0"] as? [String: Any] {
            fields["canceledAt"] = nil
            object["task"] = ["_0": fields]
        } else {
            object = object.mapValues(withoutNewFields)
        }
        return object
    }

    // MARK: Fetching

    func refetch(_ store: EnginelessStore, _ app: CommandLayer) async throws {
        let records = try await iCloud.load()
        try await arriving(at: app) { try await store.refetch(records) }
    }

    /// Lets something arrive and waits until the app shows it.
    func arriving(at app: CommandLayer, _ fetch: () async throws -> Void) async throws {
        _ = try await titles(app)
        var updates = await app.updates().makeAsyncIterator()
        try await fetch()
        _ = await updates.next()
    }

    // MARK: Reading

    /// The Tasks in each column, by title.
    func board(_ app: CommandLayer, _ projectKey: String?) async throws -> [String: [String]] {
        let board = if let projectKey {
            try await app.execute(ListTasks(.board(.project(projectKey))), as: .user)
        } else {
            try await app.execute(ListTasks(.board()), as: .user)
        }
        return Dictionary(uniqueKeysWithValues: board.groups.map { ($0.name, $0.tasks.map(\.title).sorted()) })
    }

    func titles(_ app: CommandLayer, _ projectKey: String? = nil) async throws -> [String] {
        let filter = projectKey.map { TaskFilter.project($0) }
        let board = try await app.execute(ListTasks(.board(filter)), as: .user)
        return board.groups.flatMap(\.tasks).map(\.title).sorted()
    }

    func task(_ key: String, _ app: CommandLayer) async throws -> Task {
        try await fillIfNeeded(app)
        return try await app.execute(GetTask(task: key), as: .user).task
    }

    /// A Status in the set of WORK.
    func status(_ name: String, _ app: CommandLayer) async throws -> Status {
        try await fillIfNeeded(app)
        let statuses = try await app.execute(ListStatuses(projectKey: "WORK"), as: .user)
        guard let status = statuses.first(where: { $0.name == name }) else {
            throw CommandError.notFound("The Status \(name)")
        }
        return status
    }

    func statusNames(_ app: CommandLayer, _ projectKey: String) async throws -> [String] {
        try await app.execute(ListStatuses(projectKey: projectKey), as: .user).map(\.name)
    }

    private func fillIfNeeded(_ app: CommandLayer) async throws {
        if app === other { try await fillICloud() }
    }
}
