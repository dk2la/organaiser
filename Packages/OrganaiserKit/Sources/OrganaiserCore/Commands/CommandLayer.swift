import Foundation

/// The single entry point of the organizer (ADR 0002): takes a command and an Actor
/// and returns the command's output or a `CommandError`.
public actor CommandLayer {
    let store: any TrackerStore
    private let clock: any WallClock
    /// The loaded Tracker data; `nil` until first use or after a failed save.
    var state: TrackerState?
    /// Merges remote changes from the store into `state` (see CommandLayer+Sync.swift).
    var remoteListener: _Concurrency.Task<Void, Never>?
    /// Remote changes that arrived while the data was loading; merged once it is loaded.
    var remoteDuringLoad: [[TrackerChange]] = []
    /// Subscribers of `updates()`.
    var updateSubscribers: [UUID: AsyncStream<Void>.Continuation] = [:]

    public init(store: any TrackerStore, clock: any WallClock) {
        self.store = store
        self.clock = clock
    }

    deinit {
        remoteListener?.cancel()
    }

    public func execute<C: Command>(_ command: C, as actor: Actor) async throws(CommandError) -> C.Output {
        let current = try await loadedState()
        let now = clock.now
        var context = CommandContext(state: current, now: now, timeZone: clock.timeZone, actor: actor)
        let output = try command.execute(in: &context)
        if command is any Query { return output }

        let changes = context.state.changes(since: current)
        guard !changes.isEmpty else { return output }

        let entry = ActivityEntry(
            id: UUID(),
            time: now,
            actor: actor,
            commandName: C.name,
            arguments: Self.arguments(of: command),
            changes: changes
        )
        var updated = context.state
        updated.activityLog.append(entry)
        // Commit before awaiting the store so a command that starts meanwhile sees this one's result.
        state = updated
        do {
            try await store.apply(changes.map(Self.storeChange) + [.save(.activityEntry(entry))])
        } catch {
            state = nil  // Reload from the store on the next command.
            throw .storageFailed(error.localizedDescription)
        }
        notifyUpdate()
        return output
    }

    private func loadedState() async throws(CommandError) -> TrackerState {
        if let state { return state }
        // Subscribe before loading so no remote change falls between the two.
        await listenToRemoteChanges()
        if let state { return state }
        remoteDuringLoad = []
        let records: [TrackerRecord]
        do {
            records = try await store.load()
        } catch {
            throw .storageFailed(error.localizedDescription)
        }
        if let state { return state }  // Another command loaded it while this one waited.
        var loaded = TrackerState(records: records)
        // Changes that arrived while loading may or may not be in `records`; merging them again is harmless.
        // The merge is also setup, not a change by an Actor, so it has no Activity log entry:
        // a new organizer gets the default Statuses, and Task keys that met from two devices
        // while this one was closed are repaired (TrackerState+Sync.swift).
        let setup = loaded.merge(remote: remoteDuringLoad.flatMap(\.self))
        remoteDuringLoad = []
        if !setup.isEmpty {
            do {
                try await store.apply(setup.map { .save($0) })
            } catch {
                throw .storageFailed(error.localizedDescription)
            }
        }
        if let state { return state }
        state = loaded
        return loaded
    }

    private static func storeChange(_ change: RecordChange) -> TrackerChange {
        if let after = change.after { return .save(after) }
        // A change always has a before or an after value.
        // swiftlint:disable:next force_unwrapping
        return .delete(change.before!.id)
    }

    private static func arguments(of command: some Command) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(command) else { return "{}" }
        return String(bytes: data, encoding: .utf8) ?? "{}"
    }
}
