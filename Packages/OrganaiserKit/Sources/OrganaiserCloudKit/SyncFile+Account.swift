import CloudKit
import CryptoKit
import Foundation
import OrganaiserCore

/// Leaving an iCloud account removes its data from this device. What that account never got would be lost, so it is
/// set aside in a file for that account and comes back when the user signs in to it again. No other account gets it.
///
/// The file of the builds that did not sync belongs to no account. When its import had not finished uploading, it is
/// imported again at once. Its records keep their ids, so those that were set aside too do not come back twice.
extension SyncFile {
    /// The names of the records that a queued change is about. The save of a record that is not here any more, because
    /// another device deleted it, is not one: nothing is left to send.
    func waiting(in queue: some Sequence<CKSyncEngine.PendingRecordZoneChange>) -> Set<String> {
        Set(queue.compactMap { change in
            let id = UploadBatch.recordID(of: change)
            if case .saveRecord = change, record(for: id) == nil { return nil }
            return id.recordName
        })
    }

    /// The records the server never got from this device.
    var neverSent: [TrackerRecord] {
        records.values.filter { !unreadable.contains($0.id) && !isOnServer($0.id) }
    }

    func isOnServer(_ id: TrackerRecordID) -> Bool {
        systemFields[CloudKitRecordMapper.recordID(for: id).recordName] != nil
    }

    /// Adds records that were set aside. They are provisional, like imported ones: where iCloud has the same record,
    /// its copy wins. One that the user changed here since stays. Returns what is new here.
    mutating func bringBack(_ unsent: [TrackerRecord]) -> [TrackerRecord] {
        unsent.compactMap { record in
            guard !isOnServer(record.id), !unreadable.contains(record.id) else { return nil }
            let here = records[record.id]
            if record.id.kind == .taskKeyCounter {
                let kept = Self.resolve(local: here, server: record)
                _ = store([.save(kept)])
                return kept == here ? nil : kept
            }
            guard here == nil || provisional.isUntouched(record.id) else { return nil }
            records[record.id] = nil
            _ = store([.saveProvisional(record)])
            return record
        }
    }
}

extension SyncFileOnDisk {
    /// `file` without the data of the account the user left, after setting aside what the account never got.
    func leave(_ account: CKRecord.ID, _ file: SyncFile) -> (file: SyncFile, problem: SyncProblem?) {
        var problem: SyncProblem?
        do {
            try setAside(file.neverSent, for: account)
        } catch {
            problem = .setAside(error)
        }
        var left = file
        left.removeAccountData()
        if file.hasImportedLocalFile, let localFile,
           let imported = try? FileTrackerStore.records(in: localFile) {
            // What was deleted since the import stays deleted.
            let present = imported.filter { file.records[$0.id] != nil }
            if !present.allSatisfy({ file.isOnServer($0.id) }) { left.importLocalFile(present) }
        }
        return (left, problem)
    }

    /// Brings back what was set aside for the account. Save `file` and then call `removeSetAside`.
    func enter(
        _ account: CKRecord.ID, _ file: inout SyncFile
    ) -> (broughtBack: [TrackerRecord], problem: SyncProblem?) {
        var broughtBack: [TrackerRecord] = []
        var problem: SyncProblem?
        for url in setAsideFiles(for: account) where !file.broughtBack.contains(url.lastPathComponent) {
            do {
                let unsent = try JSONDecoder().decode([TrackerRecord].self, from: Data(contentsOf: url))
                broughtBack += file.bringBack(unsent)
                file.broughtBack.insert(url.lastPathComponent)
            } catch {
                problem = .setAsideUnreadable(url, error)
            }
        }
        return (broughtBack, problem)
    }

    /// Removes the files whose records are in `file`, once it is saved.
    func removeSetAside(in file: SyncFile) {
        for name in file.broughtBack { try? FileManager.default.removeItem(at: directory.appending(path: name)) }
    }

    private var directory: URL { url.deletingLastPathComponent() }

    private func setAside(_ records: [TrackerRecord], for account: CKRecord.ID) throws {
        guard !records.isEmpty else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // A new file each time: an earlier one may still be there because it could not be read.
        let file = directory.appending(path: "\(prefix(for: account))\(UUID().uuidString).json")
        try JSONEncoder().encode(records).write(to: file, options: .atomic)
    }

    private func setAsideFiles(for account: CKRecord.ID) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
        return names.filter { $0.hasPrefix(prefix(for: account)) }.sorted().map { directory.appending(path: $0) }
    }

    /// The name of the sync file, which every CloudKit environment has its own of, and a digest of the account's id.
    private func prefix(for account: CKRecord.ID) -> String {
        let digest = SHA256.hash(data: Data(account.recordName.utf8)).prefix(16)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "\(url.deletingPathExtension().lastPathComponent)-unsent-\(hex)-"
    }
}
