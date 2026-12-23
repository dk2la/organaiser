import Foundation

/// Sync: changes made on another device reach the command layer through the store's
/// `remoteChanges()` and are merged into its data without Activity log entries of their own
/// (the other device already logged them, and its entries arrive too).
extension CommandLayer {
    /// A stream that yields whenever the Tracker data changes, by a command here or by sync.
    /// Screens re-query when it yields. Each call returns a new stream.
    public func updates() -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        continuation.onTermination = { [weak self] _ in
            _Concurrency.Task { await self?.removeUpdateSubscriber(id) }
        }
        updateSubscribers[id] = continuation
        return stream
    }

    func notifyUpdate() {
        for subscriber in updateSubscribers.values { subscriber.yield() }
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
        defer { notifyUpdate() }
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
