import CloudKit
import Foundation
@testable import OrganaiserCloudKit
@testable import OrganaiserCore
import Testing

/// The sync file is a database that gets only what changed. What is read from it must always be what a file written
/// from scratch would hold.
struct SyncFileOnDiskTests {
    private let folder = SyncFolder()
    private let samples = CloudKitRecordMapperTests.samples

    private var databaseFile: URL { TrackerDatabase.file(besides: folder.syncFileOnDisk.url) }

    private func size(of file: URL) -> Int {
        (try? FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.size] as? Int) ?? 0
    }

    private func written() -> Int {
        size(of: databaseFile) + size(of: URL(filePath: databaseFile.path(percentEncoded: false) + "-wal"))
    }

    @Test func everythingInTheFileIsReadBack() throws {
        defer { folder.remove() }
        var file = SyncFile()
        for record in samples { _ = try file.receive(CloudKitRecordMapper.makeCKRecord(for: record), queued: []) }
        _ = file.store([.saveProvisional(.status(Status.defaults[0])), .delete(samples[1].id), .save(samples[2])])
        file.refused = ["task.1"]
        file.unreadable = [TrackerRecordID(kind: .note, name: "2")]
        file.keptFor = "someone"
        file.broughtBack = ["a.json"]
        file.importLocalFile([])

        try folder.syncFileOnDisk.save(file)
        let read = try folder.syncFileOnDisk.load().file

        #expect(read.records == file.records)
        #expect(read.records[samples[1].id] == nil)
        #expect(read.systemFields == file.systemFields)
        #expect(read.unsent == file.unsent)
        #expect(!read.unsent.isEmpty)
        #expect(read.details == file.details)
    }

    @Test func changesAddUpToTheSameFile() throws {
        defer { folder.remove() }
        let disk = folder.syncFileOnDisk
        var file = SyncFile()
        _ = file.store(samples.map { .save($0) })
        try disk.save(&file)
        for record in samples.prefix(6) { file.saved(try CloudKitRecordMapper.makeCKRecord(for: record)) }
        try disk.save(&file)
        _ = file.store([.delete(samples[0].id)])
        _ = file.receiveDeletion(of: CloudKitRecordMapper.recordID(for: samples[3].id))
        file.refused.insert("task.1")
        try disk.save(&file)

        let read = try folder.syncFileOnDisk.load().file

        #expect(read.records == file.records)
        #expect(read.records.count == samples.count - 2)
        #expect(read.systemFields == file.systemFields)
        #expect(read.unsent == file.unsent)
        #expect(read.refused == ["task.1"])
    }

    /// Two copies of one file go different ways, and the older one is saved last: all of it counts.
    @Test func aFileThatWasMadeFromAnEarlierOneIsWrittenCompletely() throws {
        defer { folder.remove() }
        let disk = folder.syncFileOnDisk
        var first = SyncFile()
        _ = first.store([.save(samples[0])])
        try disk.save(&first)
        var second = first
        _ = first.store([.save(samples[1])])
        try disk.save(&first)
        _ = second.store([.save(samples[2])])
        try disk.save(&second)

        #expect(try folder.syncFileOnDisk.load().file.records == second.records)
    }

    @Test func whatCouldNotBeSavedIsSavedTheNextTime() throws {
        defer { folder.remove() }
        let disk = folder.syncFileOnDisk
        var file = SyncFile()
        _ = file.store([.save(samples[0])])
        try disk.save(&file)
        _ = file.store([.save(samples[1])])
        let kept = file
        let path = databaseFile.path(percentEncoded: false)
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: path)
        #expect(throws: (any Error).self) { try folder.syncFileOnDisk.save(&file) }
        try FileManager.default.setAttributes([.immutable: false], ofItemAtPath: path)
        try disk.save(&file)

        #expect(try folder.syncFileOnDisk.load().file.records == kept.records)
    }

    @Test func aNewStateOfTheEngineWritesAFewKilobytes() async throws {
        defer { folder.remove() }
        let disk = folder.syncFileOnDisk
        var file = SyncFile()
        let body = String(repeating: "word ", count: 200)
        _ = file.store((0..<2_000).map { number in
            .save(.note(Note(id: UUID(), title: "Note \(number)", body: body, createdAt: .now)))
        })
        try disk.save(&file)
        let before = written()

        file.engineState = nil
        try disk.save(&file)
        _ = file.store([.save(samples[0])])
        try disk.save(&file)

        // The log of the database only grows here: less than two megabytes are in it.
        #expect(written() - before < 100_000)
        #expect(try folder.syncFileOnDisk.load().file.records == file.records)
    }

    // MARK: The JSON file of earlier versions

    @Test func theJSONFileOfAnEarlierVersionIsReadOnceAndRemoved() async throws {
        defer { folder.remove() }
        let app = folder.appWithSync()
        _ = try await app.commands.execute(CreateTask(title: "Old Task"), as: .user)
        let old = try await app.store.file()
        try folder.makeSyncFileOld()

        let read = try folder.syncFileOnDisk.load().file

        #expect(read.records == old.records)
        #expect(read.unsent == old.unsent)
        #expect(!FileManager.default.fileExists(atPath: folder.syncFileOnDisk.url.path(percentEncoded: false)))
        // It is in the database itself, not in its log, which a power failure could still take.
        #expect(size(of: databaseFile) > 0)
        #expect(size(of: URL(filePath: databaseFile.path(percentEncoded: false) + "-wal")) == 0)
        #expect(try folder.syncFileOnDisk.load().file.records == old.records)
    }

    @Test func aDamagedJSONFileStaysForTheNextTime() throws {
        defer { folder.remove() }
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: folder.syncFileOnDisk.url)

        #expect(throws: (any Error).self) { try folder.syncFileOnDisk.load() }
        #expect(try Data(contentsOf: folder.syncFileOnDisk.url) == Data("not json".utf8))
    }

    // MARK: Accounts

    @Test func nothingOfAnAccountIsLeftInTheFileAfterSigningOut() async throws {
        defer { folder.remove() }
        let secret = "Something only this account knows"
        let (app, store) = folder.appWithSync()
        for number in 0..<50 {
            _ = try await app.execute(CreateNote(title: "\(secret) \(number)"), as: .user)
        }
        try await store.sync(with: ICloud())
        try await store.signOut()

        for name in try FileManager.default.contentsOfDirectory(atPath: folder.url.path(percentEncoded: false)) {
            let content = try Data(contentsOf: folder.url.appending(path: name))
            #expect(content.range(of: Data(secret.utf8)) == nil, "\(name)")
        }
    }
}
