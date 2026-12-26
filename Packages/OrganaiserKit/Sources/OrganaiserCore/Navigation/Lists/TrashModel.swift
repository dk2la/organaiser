import Observation

/// The Trash screen: what was deleted, latest first, the highlighted item, and its actions for the keys and the command
/// palette. Listing, restoring and deleting go through the command layer. Deleting for good asks first.
@MainActor
@Observable
public final class TrashModel: ScreenActions {
    /// What the user is asked before it is deleted for good.
    public enum Question: Hashable, Sendable {
        case item(TrashEntry)
        case everything
    }

    private let commands: CommandLayer

    public private(set) var entries: [TrashEntry] = []
    private var highlight = RowHighlight<TrashEntry.ID>()
    public var question: Question?
    /// The last command error, shown above the list.
    public private(set) var errorMessage: String?
    @ObservationIgnored private var running: _Concurrency.Task<Void, Never>?

    public init(commands: CommandLayer) {
        self.commands = commands
    }

    public func refresh() async {
        do {
            entries = try await commands.execute(ListTrash(), as: .user)
            highlight.follow(entries.map(\.id))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Re-queries whenever the Tracker data changes, including changes synced from another device.
    public func followUpdates() async {
        for await _ in await commands.updates() {
            await refresh()
        }
    }

    public func restore(_ entry: TrashEntry) async {
        await run(RestoreFromTrash(item: entry.id))
    }

    /// The answer Yes to `question`.
    public func confirm(_ question: Question) async {
        self.question = nil
        switch question {
        case .item(let entry): await run(DeleteFromTrash(item: entry.id))
        case .everything: await run(EmptyTrash())
        }
    }

    private func run(_ command: some Command) async {
        do {
            _ = try await commands.execute(command, as: .user)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    // MARK: The highlighted item

    public var highlighted: TrashEntry? { entries.first { $0.id == highlight.id } }

    public func highlight(_ entry: TrashEntry) {
        highlight.set(entry.id, in: entries.map(\.id))
    }

    public var area: Area { .trash }
    public var subjectName: String? { highlighted?.readableName }
    public var itemActions: [AppAction] { highlighted == nil ? [] : [.restore, .deletePermanently] }
    public var screenActions: [AppAction] { entries.isEmpty ? [] : [.emptyTrash] }

    public func perform(_ action: AppAction) -> Bool {
        switch action {
        case .highlightPrevious: highlight.move(by: -1, in: entries.map(\.id))
        case .highlightNext: highlight.move(by: 1, in: entries.map(\.id))
        case .restore: if let highlighted { restoreNow(highlighted) }
        case .deletePermanently: if let highlighted { question = .item(highlighted) }
        case .emptyTrash: if !entries.isEmpty { question = .everything }
        default: return false
        }
        return true
    }

    private func restoreNow(_ entry: TrashEntry) {
        let previous = running
        running = _Concurrency.Task { [weak self] in
            await previous?.value
            await self?.restore(entry)
        }
    }

    /// Waits until the actions are done.
    func settle() async { await running?.value }
}
