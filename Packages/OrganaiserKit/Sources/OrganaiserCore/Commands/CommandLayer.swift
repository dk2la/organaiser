import Foundation

/// The single entry point of the organizer: takes a command and an Actor
/// and returns the command's output or a `CommandError`.
public actor CommandLayer {
    let store: any TrackerStore
    let calendar: any CalendarStore
    /// The Capture pipeline the Capture commands use for their slow work; nil when the app has none.
    public nonisolated let capturePipeline: CapturePipeline?
    /// Reads GitHub for `RefreshGitHub`; nil on a device that does not.
    public nonisolated let gitHub: GitHubReader?
    let clock: any WallClock
    /// How the user writes dates.
    public nonisolated var locale: Locale { clock.locale }
    public nonisolated var timeZone: TimeZone { clock.timeZone }
    let ownChangeStore: any OwnChangeStore
    /// The user's changes on this device that `UndoLastChange` can still undo, oldest first.
    var ownChanges: [ActivityEntry.ID]
    /// The loaded Tracker data; `nil` until first use or after a failed save.
    var state: TrackerState? {
        didSet { derived = DerivedData(after: derived) }
    }
    /// What queries worked out from `state`.
    private(set) var derived = DerivedData()
    /// True while a command runs; commands run one at a time (see `execute`).
    private var isRunning = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    /// Whether a fetch has brought a part of what is on the server, and more follows.
    var isFetching = false
    /// Merges remote changes from the store into `state` (see CommandLayer+Sync.swift).
    var remoteListener: _Concurrency.Task<Void, Never>?
    /// Remote changes that arrived while the data was loading; merged once it is loaded.
    var remoteDuringLoad: [RemoteChanges] = []
    /// Subscribers of `updates()`.
    var updateSubscribers: [UUID: UpdateSubscriber] = [:]

    /// `calendar` defaults to an empty in-memory calendar so Tracker-only tests need not pass one;
    /// the apps pass the EventKit adapter. `capture` is what the Capture commands use to transcribe and
    /// make Proposals; without it they fail with `CaptureError.notSetUp`. `gitHub` is only for the
    /// Mac. `ownChanges` remembers what `UndoLastChange` undoes; the default forgets it when the app quits.
    public init(
        store: any TrackerStore,
        calendar: any CalendarStore = InMemoryCalendarStore(),
        clock: any WallClock,
        capture: CapturePipeline? = nil,
        gitHub: GitHubReader? = nil,
        ownChanges: any OwnChangeStore = InMemoryOwnChangeStore()
    ) {
        self.store = store
        self.calendar = calendar
        self.clock = clock
        self.capturePipeline = capture
        self.gitHub = gitHub
        self.ownChangeStore = ownChanges
        self.ownChanges = ownChanges.load()
    }

    deinit {
        remoteListener?.cancel()
    }

    public func execute<C: Command>(_ given: C, as actor: Actor) async throws(CommandError) -> C.Output {
        // Slow work (an LLM call, transcription) runs first, so other commands are not held up meanwhile.
        let command = try await prepare(given, as: actor)
        // A command may await the calendar while it runs. Running commands one at a time keeps a
        // second command from starting on the same state and overwriting the first one's changes.
        await startRunning()
        defer { finishRunning() }
        let now = clock.now
        let isQuery = command is any Query
        let (current, derived) = try await rolledOverState(at: now, saving: !isQuery)
        var context = CommandContext(
            state: current, now: now, timeZone: clock.timeZone, firstWeekday: clock.firstWeekday,
            locale: clock.locale, actor: actor, calendar: calendar, ownChanges: ownChanges)
        (context.derived, context.sprintIndex) = (derived, derived.sprints(of: current, at: now))
        var output = try await output(of: command, in: &context)
        // Undoing brings back what was, whatever follows from it otherwise.
        if !isQuery, ![UndoChange.name, UndoLastChange.name].contains(C.name) {
            context.joinSprints(since: current)
        }
        // Another sprint can follow from what the command did.
        output = context.state.withVisibleValues(output, sprints: isQuery
            ? derived.sprints(of: current, at: now)
            : context.state.rolledOver(at: now, since: derived.lastRolledOver).sprints)
        if isQuery { return output }

        let changes = context.state.changes(since: current)
        guard !changes.isEmpty || !context.eventChanges.isEmpty else { return output }

        let entry = ActivityEntry(
            id: context.entryID ?? UUID(),
            time: now,
            actor: C.automaticRule.map { .automatic(rule: $0) } ?? actor,
            commandName: C.name,
            arguments: Self.arguments(of: command),
            changes: context.continuedEntry?.changes.continued(by: changes) ?? changes,
            eventChanges: context.eventChanges,
            relatedTasks: context.state.relatedTasks(of: changes)
        )
        let isLogged = context.continuedEntry == nil || !entry.marks.isEmpty
        let unsavedStatuses = current.unsavedStatuses(before: changes)
        // Sync may have merged remote changes while the command awaited the calendar:
        // apply this command's changes on top of them instead of replacing them. If the data was
        // dropped meanwhile (saving a sync repair failed), it stays dropped: the next command
        // reloads it from the store, which holds both the remote changes and this command's.
        // Commit before awaiting the store so a command that starts meanwhile sees this one's result.
        state?.take(
            changes, saving: unsavedStatuses, entry: isLogged ? entry : nil, insteadOf: context.continuedEntry?.id)
        do {
            try await store.apply(
                unsavedStatuses.map { .saveProvisional(.status($0)) }
                    + changes.map(Self.storeChange)
                    + [isLogged ? .save(.activityEntry(entry)) : .delete(TrackerRecord.activityEntry(entry).id)])
        } catch {
            state = nil  // Reload from the store on the next command.
            throw .storageFailed(error.localizedDescription)
        }
        remember(ownChanges: context.ownChanges + (isLogged && entry.isOwnTrackerChange ? [entry.id] : []))
        notifyUpdate(of: entry.changedKinds
            .union(context.continuedEntry?.changedKinds ?? [])
            .union(changes.compactMap { ($0.after ?? $0.before)?.id.kind })
            .union(unsavedStatuses.isEmpty ? [] : [.status]))
        return output
    }

    /// An Agent with this name connected: remembers it, to suggest it for Tasks. It is not a change in the
    /// Activity log.
    public func noteConnectedAgent(named name: String) async throws(CommandError) {
        guard let name = TrackerState.validAgentName(name) else { return }
        await startRunning()
        defer { finishRunning() }
        let known = try await loadedState().connectedAgents.values
        guard !known.contains(where: { $0.name == name }) else { return }
        let agent = ConnectedAgent(id: UUID(), name: name, connectedAt: clock.now)
        state?.connectedAgents[agent.id] = agent
        do {
            try await store.apply([.save(.connectedAgent(agent))])
        } catch {
            state = nil  // Reload from the store on the next command.
            throw .storageFailed(error.localizedDescription)
        }
        notifyUpdate(of: [.connectedAgent])
    }

    /// Runs the command. When it fails, only what it did to `ownChanges` counts (see `UndoLastChange`).
    private func output<C: Command>(
        of command: C, in context: inout CommandContext
    ) async throws(CommandError) -> C.Output {
        do {
            return try await command.execute(in: &context)
        } catch {
            remember(ownChanges: context.ownChanges)
            throw error
        }
    }

    /// Runs the slow part of a `PreparedCommand` on the data as it is now; other commands are returned as is.
    private func prepare<C: Command>(_ command: C, as actor: Actor) async throws(CommandError) -> C {
        guard let preparing = command as? any PreparedCommand else { return command }
        let context = PreparationContext(
            state: try await loadedState(), now: clock.now, timeZone: clock.timeZone, actor: actor,
            capture: capturePipeline, gitHub: gitHub, canRunAutomaticRules: await store.canRunAutomaticRules())
        return try await Self.prepare(preparing, in: context) as? C ?? command
    }

    private static func prepare<P: PreparedCommand>(
        _ command: P, in context: PreparationContext
    ) async throws(CommandError) -> any PreparedCommand {
        try await command.prepared(in: context)
    }

    func startRunning() async {
        guard isRunning else {
            isRunning = true
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    func finishRunning() {
        if waiting.isEmpty {
            isRunning = false
        } else {
            waiting.removeFirst().resume()  // Hand over to the next command; isRunning stays true.
        }
    }

    func loadedState() async throws(CommandError) -> TrackerState {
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
        // Changes that arrive while the setup is saved are merged too, before anyone sees the data.
        repeat {
            let arrived = RemoteChanges(
                remoteDuringLoad.flatMap(\.changes), isComplete: remoteDuringLoad.last?.isComplete ?? false)
            if !remoteDuringLoad.isEmpty { isFetching = !arrived.isComplete }
            remoteDuringLoad = []
            let setup = loaded.merge(remote: arrived)
            guard !setup.isEmpty else { continue }
            do {
                try await store.apply(setup)
            } catch {
                throw .storageFailed(error.localizedDescription)
            }
        } while !remoteDuringLoad.isEmpty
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
