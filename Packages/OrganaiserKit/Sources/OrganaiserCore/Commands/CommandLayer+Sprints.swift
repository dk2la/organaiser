import Foundation

/// The end of sprints, which no Actor asks for: the app itself records it.
extension CommandLayer {
    /// Records the end of every sprint that is over and tells when the next one ends; nil when no Project uses sprints.
    /// The apps call it while they are active: at the start, whenever the data changed and when a sprint ends.
    ///
    /// Nothing depends on when that is: every command and query sees the sprints as they are at its time.
    @discardableResult
    public func rollOverSprints() async throws(CommandError) -> Date? {
        await startRunning()
        defer { finishRunning() }
        let now = clock.now
        let state = try await rolledOverState(at: now, saving: true)
        return SprintIndex(state, now: now).nextEnd(after: now)
    }

    /// The data with the results of all sprints that are over at `now`. They are stored only when `saving`, and only
    /// while this device has everything the server has: what is missing or provisional could give another result.
    func rolledOverState(at now: Date, saving: Bool) async throws(CommandError) -> TrackerState {
        var rolled = try await loadedState()
        guard !rolled.rollOverSprints(at: now).isEmpty, saving, await mayRecordSprints() else { return rolled }

        // Sync may have brought something meanwhile, even the results themselves.
        let latest = try await loadedState()
        rolled = latest
        let results = rolled.rollOverSprints(at: now)
        guard !results.isEmpty else { return rolled }
        var changes: [TrackerChange] = []
        for result in results {
            let entry = rolled.rolloverEntry(for: result)
            let records = [TrackerRecord.sprintResult(result), .activityEntry(entry)]
            // What another device recorded first stays; a correction is meant to replace it.
            let isNew = latest.sprintResults[result.id] == nil
            changes += records.map { isNew ? .saveProvisional($0) : .save($0) }
            rolled.activityLog.removeAll { $0.id == entry.id }
            rolled.activityLog.append(entry)
        }
        rolled.activityLog.sort { $0.time < $1.time }
        state = rolled
        do {
            try await store.apply(changes)
        } catch {
            state = nil  // Reload from the store on the next command.
            throw .storageFailed(error.localizedDescription)
        }
        notifyUpdate()
        return rolled
    }

    private func mayRecordSprints() async -> Bool {
        guard !isFetching else { return false }
        return await store.canRunAutomaticRules()
    }
}
