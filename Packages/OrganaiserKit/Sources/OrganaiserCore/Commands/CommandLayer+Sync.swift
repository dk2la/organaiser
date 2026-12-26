import Foundation

/// Sync: changes made on another device reach the command layer through the store's
/// `remoteChanges()` and are merged into its data without Activity log entries of their own
/// (the other device already logged them, and its entries arrive too).
extension CommandLayer {
    /// A stream that yields whenever the Tracker data changes, by a command here or by sync.
    /// Screens re-query when it yields. Each call returns a new stream.
    /// - Parameter ignored: the kinds of records that make no difference to the caller. It hears nothing when only
    ///   those changed, such as a Note that is saved every few seconds while the user writes.
    public func updates(ignoring ignored: Set<TrackerRecordID.Kind> = []) -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        continuation.onTermination = { [weak self] _ in
            _Concurrency.Task { await self?.removeUpdateSubscriber(id) }
        }
        updateSubscribers[id] = UpdateSubscriber(ignored: ignored, stream: continuation)
        return stream
    }

    /// A stream that yields whenever the calendars may have changed, also by another app.
    public func calendarChanges() -> AsyncStream<Void> { calendar.changes() }

    /// Tells those that depend on one of these kinds of records, or everyone when it is nil.
    func notifyUpdate(of changed: Set<TrackerRecordID.Kind>? = nil) {
        for subscriber in updateSubscribers.values where changed?.isSubset(of: subscriber.ignored) != true {
            subscriber.stream.yield()
        }
    }

    func listenToRemoteChanges() async {
        guard remoteListener == nil else { return }
        // Mark as started before awaiting, so a concurrent first command does not subscribe twice.
        remoteListener = _Concurrency.Task {}
        let changes = await store.remoteChanges()
        remoteListener = _Concurrency.Task { [weak self] in
            for await batch in changes {
                await self?.receiveRemote(batch)
            }
        }
    }

    /// Merges changes another device made. Without loaded data they are kept for the next load,
    /// which may already have read the store before they arrived.
    func receiveRemote(_ remote: RemoteChanges) async {
        guard var current = state else {
            remoteDuringLoad.append(remote)
            return
        }
        let writeBack = current.merge(remote: remote)
        // The end of a fetch can be all the app waits for (see `rollOverSprints`).
        let isEndOfFetch = isFetching && remote.isComplete
        isFetching = !remote.isComplete
        guard !remote.changes.isEmpty || !writeBack.isEmpty || isEndOfFetch else { return }
        state = current
        defer { notifyUpdate(of: isEndOfFetch ? nil : Set((remote.changes + writeBack).flatMap(\.changedKinds))) }
        guard !writeBack.isEmpty else { return }
        do {
            try await store.apply(writeBack)
        } catch {
            state = nil  // Reload (and repair again) on the next command.
        }
    }

    private func removeUpdateSubscriber(_ id: UUID) {
        updateSubscribers[id] = nil
    }
}

/// Someone who gets `CommandLayer.updates(ignoring:)`.
struct UpdateSubscriber {
    let ignored: Set<TrackerRecordID.Kind>
    let stream: AsyncStream<Void>.Continuation
}

extension Set<TrackerRecordID.Kind> {
    /// What makes no difference to Tasks, their views and what they add up to.
    static let besideTasks: Set = [.note, .capture, .comment, .taskDraft, .activityEntry]
    /// What makes no difference to a list of Notes.
    static let besideNotes = Set(TrackerRecordID.Kind.allCases).subtracting([.note, .capture, .project])
}

extension ActivityEntry {
    /// What changes with the entry: the log, the time each record was changed last, and the Agents that are known.
    var changedKinds: Set<TrackerRecordID.Kind> {
        var kinds = Set(marks.map(\.kind)).union([.activityEntry])
        if case .agent = actor { kinds.insert(.connectedAgent) }
        return kinds
    }
}

private extension TrackerChange {
    var changedKinds: Set<TrackerRecordID.Kind> {
        switch self {
        case .save(.activityEntry(let entry)), .saveProvisional(.activityEntry(let entry)): entry.changedKinds
        case .save(let record), .saveProvisional(let record): [record.id.kind]
        // What the entry was about is not known any more.
        case .delete(let id): id.kind == .activityEntry ? Set(TrackerRecordID.Kind.allCases) : [id.kind]
        }
    }
}
