import CloudKit
import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore
import Testing

/// CloudKit takes at most 1 MB per record, files aside, and a change of many Tasks is one Activity log entry.
struct LargeEntryTests {
    private static let recordLimit = 1_000_000

    /// The bytes that count for CloudKit's limit.
    private func size(of record: CKRecord) -> Int {
        record.allKeys().reduce(0) { $0 + ((record[$1] as? String)?.utf8.count ?? 8) }
    }

    @Test func aChangeOfHundredsOfTasksWithLongDescriptionsReachesTheOtherDeviceAsOneUndo() async throws {
        let folders = [SyncFolder(), SyncFolder()]
        defer { folders.forEach { $0.remove() } }
        let iCloud = ICloud()
        let mac = folders[0].appWithSync(), iPhone = folders[1].appWithSync()
        let description = String(repeating: "Ein längerer Text über die Aufgabe. ", count: 120)
        _ = try await mac.commands.execute(CreateTasks((1...400).map { number in
            NewTask(title: "Task \(number)", fields: TaskFields(description: "\(number) \(description)"))
        }), as: .user)
        _ = try await mac.commands.execute(UpdateTasks((1...400).map {
            TaskUpdate(task: "T-\($0)", fields: TaskFields(priority: .high))
        }), as: .user)
        let log = try await mac.commands.execute(ListActivityLog(), as: .user)
        #expect(log.map(\.commandName) == ["update_tasks", "create_tasks"])

        _ = try await mac.store.load()
        try await mac.store.sync(with: iCloud)
        try await iPhone.store.fetch(from: iCloud)

        defer { LargeValues.removeFile(of: CloudKitRecordMapper.recordID(for: TrackerRecord.activityEntry(log[0]).id)) }
        defer { LargeValues.removeFile(of: CloudKitRecordMapper.recordID(for: TrackerRecord.activityEntry(log[1]).id)) }
        for record in await iCloud.records.values { #expect(size(of: record) < Self.recordLimit) }
        #expect(Set(try await iPhone.commands.execute(ListActivityLog(), as: .user)) == Set(log))
        let update = try #require(log.first)
        try await iPhone.commands.execute(UndoChange(entryID: update.id), as: .user)
        let tasks = try await iPhone.commands.execute(ListTasks(.board()), as: .user).groups.flatMap(\.tasks)
        #expect(tasks.count == 400)
        #expect(tasks.allSatisfy { $0.priority == nil && $0.description?.hasSuffix(description.trimmed) == true })
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
