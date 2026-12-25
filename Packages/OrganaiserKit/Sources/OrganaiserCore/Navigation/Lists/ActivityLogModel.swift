import Observation

/// The Activity log screen: the changes, newest first, the highlighted one, and its actions for the keys and the
/// command palette. Listing and undo go through the command layer.
@MainActor
@Observable
public final class ActivityLogModel: ScreenActions {
    private let commands: CommandLayer

    public private(set) var entries: [ActivityEntry] = []
    private var highlight = RowHighlight<ActivityEntry.ID>()
    /// Which Actor's changes to show; `nil` shows all.
    public var actorFilter: ActorFilter? {
        didSet { run { await $0.refresh() } }
    }
    /// The last command error (e.g. an undo that is no longer possible), shown above the list.
    public private(set) var errorMessage: String?
    @ObservationIgnored private var running: _Concurrency.Task<Void, Never>?

    public init(commands: CommandLayer) {
        self.commands = commands
    }

    public func refresh() async {
        do {
            entries = try await commands.execute(ListActivityLog(actor: actorFilter), as: .user)
            highlight.follow(entries.map(\.id))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Re-lists the entries whenever the Tracker data changes: a command here, an Agent's change or
    /// changes synced from another device. Runs until the calling task is cancelled.
    public func followUpdates() async {
        for await _ in await commands.updates() {
            await refresh()
        }
    }

    public func undo(_ entry: ActivityEntry) async {
        do {
            try await commands.execute(UndoChange(entryID: entry.id), as: .user)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    // MARK: The highlighted change

    public var highlighted: ActivityEntry? { entries.first { $0.id == highlight.id } }

    public func highlight(_ entry: ActivityEntry) {
        highlight.set(entry.id, in: entries.map(\.id))
    }

    public var area: Area { .activityLog }
    public var subjectName: String? { highlighted?.summary }
    public var itemActions: [AppAction] { highlighted == nil ? [] : [.undoEntry] }
    public var screenActions: [AppAction] { [] }

    public func perform(_ action: AppAction) -> Bool {
        switch action {
        case .highlightPrevious: highlight.move(by: -1, in: entries.map(\.id))
        case .highlightNext: highlight.move(by: 1, in: entries.map(\.id))
        case .undoEntry: if let highlighted { run { await $0.undo(highlighted) } }
        default: return false
        }
        return true
    }

    private func run(_ work: @escaping @MainActor (ActivityLogModel) async -> Void) {
        let previous = running
        running = _Concurrency.Task { [weak self] in
            await previous?.value
            if let self { await work(self) }
        }
    }

    /// Waits until the actions are done.
    func settle() async { await running?.value }
}
