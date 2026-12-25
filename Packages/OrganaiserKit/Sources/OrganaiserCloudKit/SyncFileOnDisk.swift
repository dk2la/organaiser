import Foundation
import OrganaiserCore

/// Reads and writes the sync file, and brings in the file of the builds that did not sync.
struct SyncFileOnDisk {
    let url: URL
    /// Where `FileTrackerStore` kept the Tracker data on this device. It is only read, never changed.
    let localFile: URL?
    /// Writes what is set aside (see `SyncFile+Account`); tests let it fail.
    var writeSetAside: @Sendable (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }

    /// The sync file, with the records of the local file imported and saved if that was not done before.
    /// A local file that cannot be read is reported and tried again at the next launch.
    func load() throws -> (file: SyncFile, importProblem: SyncProblem?) {
        var file = SyncFile()
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            file = try JSONDecoder().decode(SyncFile.self, from: Data(contentsOf: url))
        }
        guard let localFile, !file.hasImportedLocalFile else { return (file, nil) }
        let records: [TrackerRecord]?
        do {
            records = try FileTrackerStore.records(in: localFile)
        } catch {
            return (file, .localFileImport(localFile, error))
        }
        file.importLocalFile(records ?? [])
        // Without a local file there is nothing to lose: the mark is saved with the first change.
        if records != nil { try save(file) }
        return (file, nil)
    }

    func save(_ file: SyncFile) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(file).write(to: url, options: .atomic)
    }
}
