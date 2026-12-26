import CloudKit
import CryptoKit
import Foundation
import OrganaiserCore

/// Leaving an iCloud account removes its data from this device. What that account has yet to get would be lost, so it
/// is set aside in a file for that account and comes back when the user signs in to it again. No other account gets it.
///
/// The file of the builds that did not sync belongs to no account. When its import had not finished uploading, it is
/// imported again at once. Its records keep their ids, so those that were set aside too do not come back twice.
struct SetAside: Codable {
    var records: [TrackerRecord] = []
    /// Those of `records` that the device added by itself, such as imported ones: iCloud's copy wins over them.
    var provisional: Set<TrackerRecordID> = []
    var deleted: Set<TrackerRecordID> = []
    /// What an Actor changed or deleted, not a repair.
    var byUser: Set<TrackerRecordID> = []
    /// The fields that `records` were read with, and what was edited while they lacked some (see `SyncFile+Refetch`).
    var knownFields = CloudKitRecordMapper.knownFields
    var edits: [TrackerRecordID: SyncFile.Edit] = [:]
}

extension SyncFile {
    // MARK: Unsent changes

    /// Whether an Actor made these changes: only then they come with an Activity log entry. Repairs and rules do not
    /// count.
    static func isByUser(_ changes: [TrackerChange]) -> Bool {
        changes.contains { change in
            guard case .save(.activityEntry(let entry)) = change else { return false }
            if case .automatic = entry.actor { return false }
            return true
        }
    }

    /// What an Actor changed or deleted and iCloud has yet to get.
    var changedByUser: Set<TrackerRecordID> { Set(unsent.lazy.filter(\.value).map(\.key)) }

    /// Deletions that iCloud has yet to hear of.
    var unsentDeletions: Set<TrackerRecordID> {
        Set(unsent.keys.filter { records[$0] == nil && !provisional.contains($0) })
    }

    /// The names of the records that a queued change is about. The save of a record that is not here any more, because
    /// another device deleted it, is not one: nothing is left to send.
    func waiting(in queue: some Sequence<CKSyncEngine.PendingRecordZoneChange>) -> Set<String> {
        Set(queue.compactMap { change in
            let id = UploadBatch.recordID(of: change)
            if case .saveRecord = change, record(for: id) == nil { return nil }
            return id.recordName
        })
    }

    /// Everything to queue for an account that has nothing of it yet, except what is held.
    var everythingToQueue: [CKSyncEngine.PendingRecordZoneChange] {
        records.keys.filter { !isHeld($0) }.map { .saveRecord(CloudKitRecordMapper.recordID(for: $0)) }
            + unsentDeletions.map { .deleteRecord(CloudKitRecordMapper.recordID(for: $0)) }
    }

    /// CloudKit took this copy of a record. A later change of it still has to be sent.
    mutating func saved(_ ckRecord: CKRecord) {
        systemFields[ckRecord.recordID.recordName] = Self.systemFields(of: ckRecord)
        uploaded(ckRecord.recordID)
        guard let id = CloudKitRecordMapper.trackerRecordID(for: ckRecord.recordID), let here = records[id] else {
            return
        }
        // A copy that cannot be read back is taken for the one that is here.
        if (try? CloudKitRecordMapper.trackerRecord(from: ckRecord))?.isSame(as: here) ?? true { unsent[id] = nil }
    }

    func isOnServer(_ id: TrackerRecordID) -> Bool {
        systemFields[CloudKitRecordMapper.recordID(for: id).recordName] != nil
    }

    // MARK: Setting aside

    /// What the account has yet to get.
    var toSetAside: SetAside {
        var aside = SetAside()
        for (id, record) in records where !unreadable.contains(id) && (!isOnServer(id) || unsent[id] != nil) {
            aside.records.append(record)
            if provisional.contains(id) { aside.provisional.insert(id) }
        }
        aside.deleted = unsentDeletions
        aside.byUser = changedByUser
        aside.knownFields = knownFields
        aside.edits = edits
        return aside
    }

    /// Adds what was set aside, as changes that wait to be sent. `later`: what the user changed or deleted here since,
    /// which stays as it is.
    mutating func bringBack(_ aside: SetAside, except later: Set<TrackerRecordID>) {
        knownFields.formIntersection(aside.knownFields)
        for record in aside.records where !unreadable.contains(record.id) {
            let id = record.id
            if id.kind == .taskKeyCounter {
                _ = store([.save(Self.resolve(local: records[id], server: record))])
            } else if later.contains(id) || aside.provisional.contains(id) && isOnServer(id) {
                continue
            } else if aside.provisional.contains(id) {
                records[id] = nil
                _ = store([.saveProvisional(record)])
            } else {
                provisional.serverHas(id)
                _ = store([.save(record)])
            }
            restoreMarks(of: id, from: aside)
        }
        for id in aside.deleted where !later.contains(id) {
            provisional.serverHas(id)
            _ = store([.delete(id)])
            restoreMarks(of: id, from: aside)
        }
    }

    private mutating func restoreMarks(of id: TrackerRecordID, from aside: SetAside) {
        if aside.byUser.contains(id) { unsent[id] = true }
        if needsRefetch, let edit = aside.edits[id] { edits[id] = edit }
    }
}

extension SyncFileOnDisk {
    /// `file` without the data of the account the user left, after setting aside what the account has yet to get.
    /// When that cannot be written and the user only signed out, the data stays, and `enter` decides about it.
    func leave(
        _ account: CKRecord.ID, _ file: SyncFile, isSignOut: Bool
    ) -> (file: SyncFile, problem: SyncProblem?) {
        leave(digest(of: account), file, isSignOut: isSignOut)
    }

    private func leave(
        _ account: String, _ file: SyncFile, isSignOut: Bool
    ) -> (file: SyncFile, problem: SyncProblem?) {
        var problem: SyncProblem?
        do {
            try setAside(file.toSetAside, for: account)
        } catch {
            if isSignOut {
                var kept = file
                kept.keptFor = account
                return (kept, .keptAfterSignOut(error))
            }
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
    func enter(_ account: CKRecord.ID, _ file: inout SyncFile) -> SyncProblem? {
        let account = digest(of: account)
        var problem: SyncProblem?
        var kept: SetAside?
        if file.keptFor == account {
            // The records themselves may be old by now: only the unsent changes count.
            kept = file.toSetAside
            file.removeAccountData()
        } else if let owner = file.keptFor {
            (file, problem) = leave(owner, file, isSignOut: false)
        }
        let later = file.changedByUser
        for url in setAsideFiles(for: account) where !file.broughtBack.contains(url.lastPathComponent) {
            do {
                file.bringBack(try JSONDecoder().decode(SetAside.self, from: Data(contentsOf: url)), except: later)
                file.broughtBack.insert(url.lastPathComponent)
            } catch {
                problem = .setAsideUnreadable(url, error)
            }
        }
        if let kept { file.bringBack(kept, except: later) }
        return problem
    }

    /// Removes the files whose records are in `file`, once it is saved.
    func removeSetAside(in file: SyncFile) {
        for name in file.broughtBack { try? FileManager.default.removeItem(at: directory.appending(path: name)) }
    }

    private var directory: URL { url.deletingLastPathComponent() }

    private func setAside(_ aside: SetAside, for account: String) throws {
        guard !aside.records.isEmpty || !aside.deleted.isEmpty else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // A new file each time, in the order of their names: an earlier one may still be there because it could not be
        // read.
        let time = Int(Date().timeIntervalSince1970 * 1000)
        let file = directory.appending(path: "\(prefix(for: account))\(time)-\(UUID().uuidString).json")
        try writeSetAside(JSONEncoder().encode(aside), file)
    }

    private func setAsideFiles(for account: String) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
        return names.filter { $0.hasPrefix(prefix(for: account)) }.sorted().map { directory.appending(path: $0) }
    }

    /// The name of the sync file, which every CloudKit environment has its own of, and the account.
    private func prefix(for account: String) -> String {
        "\(url.deletingPathExtension().lastPathComponent)-unsent-\(account)-"
    }

    private func digest(of account: CKRecord.ID) -> String {
        SHA256.hash(data: Data(account.recordName.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}
