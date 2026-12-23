import CloudKit
import Foundation
import OrganaiserCore

// MARK: - CKSyncEngineDelegate

extension CloudKitTrackerStore: CKSyncEngineDelegate {
    public func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            guard var updated = try? loadedData() else { return }
            updated.engineState = update.stateSerialization
            saveLogging(updated)
        case .accountChange(let change):
            handleAccountChange(change, engine: syncEngine)
        case .fetchedDatabaseChanges(let changes):
            handleFetchedDatabaseChanges(changes, engine: syncEngine)
        case .fetchedRecordZoneChanges(let changes):
            handleFetchedRecordZoneChanges(changes, engine: syncEngine)
        case .sentRecordZoneChanges(let sent):
            handleSentRecordZoneChanges(sent, engine: syncEngine)
        case .didFetchRecordZoneChanges(let fetched) where fetched.zoneID == CloudKitRecordMapper.zoneID:
            handleFetchedZone(error: fetched.error, engine: syncEngine)
        case .sentDatabaseChanges(let sent):
            handleSentDatabaseChanges(sent)
        case .willFetchChanges, .willFetchRecordZoneChanges, .didFetchRecordZoneChanges, .didFetchChanges,
             .willSendChanges, .didSendChanges:
            break
        @unknown default:
            logger.info("Unknown sync event: \(event.description, privacy: .public)")
        }
    }

    public func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard let current = try? loadedData(), current.keptFor == nil else { return nil }
        guard !current.holdsUploads else {
            // A new device, or one that needs everything again, sends nothing before it knows what the server has.
            startFirstFetch()
            return nil
        }
        var pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        // A record deleted locally after its save was queued has nothing left to send.
        let gone = pending.filter { change in
            guard case .saveRecord(let recordID) = change else { return false }
            return current.record(for: recordID) == nil
        }
        syncEngine.state.remove(pendingRecordZoneChanges: gone)
        pending.removeAll(where: gone.contains)

        while !pending.isEmpty {
            let chosen = UploadBatch.next(from: pending, limit: batchLimit)
            var records: [CKRecord.ID: CKRecord] = [:]
            var unmappable: [CKSyncEngine.PendingRecordZoneChange] = []
            for case .saveRecord(let recordID) in chosen {
                guard let record = current.record(for: recordID) else { continue }
                do {
                    records[recordID] = try ckRecord(for: record)
                } catch {
                    logError("Could not map \(recordID.recordName)", error)
                    unmappable.append(.saveRecord(recordID))
                }
            }
            if !unmappable.isEmpty { refuse(unmappable, engine: syncEngine) }
            let sendable = chosen.filter { !unmappable.contains($0) }
            let toSave = records
            if let batch = await CKSyncEngine.RecordZoneChangeBatch(
                pendingChanges: sendable, recordProvider: { toSave[$0] }) { return batch }
            pending.removeAll(where: chosen.contains)
        }
        return nil
    }

    /// Records this version cannot write to CloudKit: kept here, reported, and tried again later.
    private func refuse(_ changes: [CKSyncEngine.PendingRecordZoneChange], engine: CKSyncEngine) {
        engine.state.remove(pendingRecordZoneChanges: changes)
        guard var updated = try? loadedData() else { return }
        updated.refused.formUnion(changes.map { UploadBatch.recordID(of: $0).recordName })
        saveLogging(updated)
        setProblem(.unsupportedRecord, for: .upload)
    }

    /// Everything the Tracker zone has was fetched, or fetching it failed.
    private func handleFetchedZone(error: CKError?, engine: CKSyncEngine) {
        if let error {
            zoneFetchFailed = true
            logError("Could not fetch the Tracker zone", error)
            if let problem = SyncProblem(fetchError: error) { setProblem(problem, for: .fetch) }
            return
        }
        guard let current = try? loadedData(), !current.needsRefetch else { return }
        let wasHoldingUploads = current.provisional.awaitsFetch
        finishFetch(engine: engine)
        if wasHoldingUploads { _Concurrency.Task { await sendNow(engine: engine) } }
    }

    private func handleSentDatabaseChanges(_ sent: CKSyncEngine.Event.SentDatabaseChanges) {
        if !sent.savedZones.isEmpty { setProblem(nil, for: .zone) }
        for failure in sent.failedZoneSaves {
            logError("Could not save the zone \(failure.zone.zoneID.zoneName)", failure.error)
            if let problem = SyncProblem(uploadError: failure.error) { setProblem(problem, for: .zone) }
        }
    }

    private func handleAccountChange(_ change: CKSyncEngine.Event.AccountChange, engine: CKSyncEngine) {
        switch change.changeType {
        case .signIn(let user):
            setProblem(nil, for: .setAside)
            enter(user)
            // Upload what was created on this device while no account was signed in.
            guard let current = try? loadedData() else { return }
            queueEverything(in: current, engine: engine)
            if current.holdsUploads { startFirstFetch() }
        case .signOut(let user):
            // The data belongs to the previous account: remove it from this device. Nothing more will arrive.
            leave(user, isSignOut: true)
        case .switchAccounts(let previous, let user):
            leave(previous, isSignOut: false)
            enter(user)
            guard let current = try? loadedData() else { return }
            queueEverything(in: current, engine: engine)
            if current.holdsUploads { startFirstFetch() }
        @unknown default:
            break
        }
    }

    private func handleFetchedDatabaseChanges(
        _ changes: CKSyncEngine.Event.FetchedDatabaseChanges, engine: CKSyncEngine
    ) {
        for deletion in changes.deletions where deletion.zoneID == CloudKitRecordMapper.zoneID {
            if deletion.reason == .encryptedDataReset {
                // The user reset their encrypted iCloud data: the local copy is all that is left.
                reuploadEverything(engine: engine)
            } else {
                // The zone was deleted (e.g. the user removed the app's iCloud data).
                deleteLocalData()
            }
        }
    }

    private func handleFetchedRecordZoneChanges(
        _ changes: CKSyncEngine.Event.FetchedRecordZoneChanges, engine: CKSyncEngine
    ) {
        guard var updated = try? loadedData() else { return }
        let queued = updated.waiting(in: engine.state.pendingRecordZoneChanges)
        var reported: [TrackerChange] = []
        for modification in changes.modifications {
            let ckRecord = modification.record
            do {
                guard let kept = try updated.receive(ckRecord, queued: queued) else { continue }
                reported.append(.save(kept))
            } catch {
                logError("Skipped \(ckRecord.recordID.recordName)", error)
                setProblem(.unreadableRecord, for: .unreadableRecord)
            }
        }
        for deletion in changes.deletions {
            if let id = updated.receiveDeletion(of: deletion.recordID) { reported.append(.delete(id)) }
        }
        saveLogging(updated)
        report(updated.changesToReport(reported))
    }

    private func handleSentRecordZoneChanges(_ sent: CKSyncEngine.Event.SentRecordZoneChanges, engine: CKSyncEngine) {
        guard var updated = try? loadedData() else { return }
        for record in sent.savedRecords { updated.saved(record) }
        // A record that is already gone from the server needs no deletion.
        let failedDeletes = sent.failedRecordDeletes.filter { ![.unknownItem, .zoneNotFound].contains($0.value.code) }
        let gone = sent.failedRecordDeletes.keys.filter { failedDeletes[$0] == nil }
        for recordID in sent.deletedRecordIDs + gone { updated.deletionUploaded(recordID) }
        for recordID in sent.savedRecords.map(\.recordID) + sent.failedRecordSaves.map(\.record.recordID) {
            LargeValues.removeFile(of: recordID)
        }

        // A record deleted meanwhile, here or on another device, has nothing left to send.
        let failures = sent.failedRecordSaves.map { ($0.record.recordID, $0.error) }
            .filter { updated.record(for: $0.0) != nil }
            + failedDeletes.map { ($0.key, $0.value) }
        for (recordID, error) in failures { logError("Could not upload \(recordID.recordName)", error) }
        let batchSize = sent.savedRecords.count + sent.failedRecordSaves.count
            + sent.deletedRecordIDs.count + sent.failedRecordDeletes.count
        let outcome = updated.uploadFailed(failures, batchSize: batchSize)
        batchLimit = UploadBatch.limit(
            after: batchLimit, rejected: outcome.batchLimit,
            hasSent: !(sent.savedRecords.isEmpty && sent.deletedRecordIDs.isEmpty))

        saveLogging(updated)
        if outcome.needsZone {
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: CloudKitRecordMapper.zoneID))])
        }
        // Refused changes wait for the next sync instead of failing in every batch until then.
        let refused = Set(failures.map(\.0).filter { updated.refused.contains($0.recordName) })
        engine.state.remove(pendingRecordZoneChanges: refused.map(updated.pendingChange(for:)))
        engine.state.add(pendingRecordZoneChanges: outcome.sendAgain.map(updated.pendingChange(for:)))
        report(outcome.reported)
        if let problem = outcome.problem {
            setProblem(problem, for: .upload)
        } else if updated.refused.isEmpty {
            setProblem(nil, for: .upload)
        }
    }

    private func reuploadEverything(engine: CKSyncEngine) {
        guard var updated = try? loadedData() else { return }
        updated.systemFields = [:]
        saveLogging(updated)
        queueEverything(in: updated, engine: engine)
    }

    /// Queues every record except provisional ones: those wait for the first complete fetch.
    private func queueEverything(in file: SyncFile, engine: CKSyncEngine) {
        engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: CloudKitRecordMapper.zoneID))])
        engine.state.add(pendingRecordZoneChanges: file.everythingToQueue)
    }

    /// The user signed out of the account or uses another one now (see `SyncFile+Account`).
    func leave(_ account: CKRecord.ID, isSignOut: Bool) {
        guard let current = try? loadedData() else { return }
        let left = disk.leave(account, current, isSignOut: isSignOut)
        replaceData(with: left.file, isComplete: isSignOut)
        setProblem(left.problem, for: .setAside)
    }

    /// The user signed in to the account: brings back what it never got.
    func enter(_ account: CKRecord.ID) {
        guard var current = try? loadedData() else { return }
        let before = current.records
        let problem = disk.enter(account, &current)
        do {
            try save(current)
            disk.removeSetAside(in: current)
        } catch {
            saveLogging(current)  // Reports it. The files stay, for the next time.
        }
        // A problem from leaving the other account stays.
        if let problem { setProblem(problem, for: .setAside) }
        report(before.keys.filter { current.records[$0] == nil }.map { .delete($0) }
            + current.records.values.filter { before[$0.id] != $0 }.map { .save($0) })
    }

    private func deleteLocalData() {
        guard var cleared = try? loadedData() else { return }
        cleared.removeAccountData()
        replaceData(with: cleared, isComplete: false)
    }

    /// `isComplete`: whether nothing follows from the server (see `RemoteChanges`). The command layer runs no rule for
    /// sprints before that, and after signing out no fetch would ever tell it.
    private func replaceData(with file: SyncFile, isComplete: Bool) {
        guard let current = try? loadedData() else { return }
        saveLogging(file)
        for source in ProblemSource.allCases where ![.localFile, .localFileImport].contains(source) {
            setProblem(nil, for: source)
        }
        let removed = current.records.keys.filter { file.records[$0] == nil }
        report(RemoteChanges(
            removed.map { .delete($0) } + file.records.values.map { .save($0) }, isComplete: isComplete))
    }
}
