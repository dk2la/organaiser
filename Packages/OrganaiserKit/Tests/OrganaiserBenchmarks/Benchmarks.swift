import CloudKit
import Foundation
@testable import OrganaiserCloudKit
@testable import OrganaiserCore
import Testing

/// How much time, processor, memory and disk the app takes on the data of `Workload`. They check nothing and run only
/// with `./run.sh bench`, one after the other, each group in a process of its own.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["ORGANAISER_BENCH"] != nil))
struct Benchmarks {
    private static let folder = FileManager.default.temporaryDirectory
        .appending(path: "organaiser-bench-\(ProcessInfo.processInfo.processIdentifier)")

    private func commands(_ store: any TrackerStore = InMemoryTrackerStore(records: Workload.records)) -> CommandLayer {
        CommandLayer(
            store: store, calendar: InMemoryCalendarStore(events: Workload.events),
            clock: FixedWallClock(now: Workload.now))
    }

    // MARK: Launch and saving

    @Test func file() async throws {
        defer { try? FileManager.default.removeItem(at: Self.folder) }
        let file = Self.folder.appending(path: "Tracker.json")
        try await FileTrackerStore(file: file).apply(Workload.records.map { .save($0) })
        // What is measured must not count what the workload itself takes.
        let before = Meter.footprint
        var kept: CommandLayer?
        try await Meter.measure("launch: load all data", runs: 2) {
            kept = nil
            let commands = self.commands(FileTrackerStore(file: file))
            _ = try await commands.execute(ListProjects(), as: .user)
            kept = commands
        }
        Meter.report("launch: memory of all data", String(format: "%.0f MB", Meter.footprint - before))
        let commands = try #require(kept)
        try await self.change(commands, "local file")
    }

    @Test func syncFile() async throws {
        defer { try? FileManager.default.removeItem(at: Self.folder) }
        let store = BenchSyncStore(disk: SyncFileOnDisk(
            url: Self.folder.appending(path: "Tracker-CloudKit.json"), localFile: nil))
        try await store.apply(Workload.records.map { .save($0) })
        try await store.markAllSent()
        try await Meter.measure("sync: the engine saves its state", runs: 3) { try await store.saveEngineState() }
        try await self.change(commands(store), "sync file")
    }

    private func change(_ commands: CommandLayer, _ place: String) async throws {
        let task = Workload.tasks[1]
        var isStarted = false
        try await Meter.measure("change: move a Task (\(place))", runs: 3) {
            isStarted.toggle()
            _ = try await commands.execute(
                MoveTask(task: task.id.uuidString, category: isStarted ? .started : .unstarted), as: .user)
        }
        let (stretch, note) = (UUID(), Workload.notes[3])
        var text = NoteText.text(of: note)
        try await Meter.measure("change: save a Note while writing (\(place))", runs: 3) {
            text += " word"
            _ = try await commands.execute(WriteNote(note: note.id, text: text, stretch: stretch), as: .user)
        }
    }

    // MARK: Commands and screens

    @Test func memory() async throws {
        let commands = self.commands()
        _ = try await commands.execute(ListProjects(), as: .user)
        try await change(commands, "in memory")
        try await Meter.measure("query: a view of all Tasks") {
            _ = try await commands.execute(ListTasks(ViewQuery(grouping: .project, closed: .all)), as: .user)
        }
        try await Meter.measure("query: a filtered board of a Project") {
            _ = try await commands.execute(
                ListTasks(ViewQuery(
                    filter: TaskFilter(conditions: [
                        TaskCondition(.project, .isOneOf, [Workload.projects[1].id.uuidString])
                    ]), grouping: .status, subgrouping: .epic, ordering: .priority)), as: .user)
        }
        try await Meter.measure("query: the list of Notes") {
            _ = try await commands.execute(ListNotes(), as: .user)
        }
        try await Meter.measure("query: Notes with a text") {
            _ = try await commands.execute(ListNotes(text: "invoice"), as: .user)
        }
        try await Meter.measure("query: a change from another device") {
            await commands.receiveRemote(RemoteChanges([.save(.task(Workload.tasks[5]))], isComplete: true))
        }
    }

    @MainActor
    @Test func screens() async throws {
        let commands = self.commands()
        let tracker = TrackerModel(commands: commands)
        tracker.open(.allTasks)
        await Meter.measure("screen: refresh the Tracker") { await tracker.refresh() }
        let notes = NoteListModel(commands: commands, keepsNoteOpen: true)
        await Meter.measure("screen: refresh the Notes") {
            await notes.refresh()
            await notes.settle()
        }
        let page = TaskPageModel(commands: commands, taskID: Workload.tasks[1].id)
        await Meter.measure("screen: refresh the page of a Task") { await page.refresh() }
        let actions = TaskActionsModel(tracker: tracker)
        actions.palette.open()
        var number = 0
        await Meter.measure("palette: a typed letter") {
            number += 1
            actions.palette.text = number.isMultiple(of: 2) ? "invo" : "invoi"
            await actions.palette.settle()
        }
        await Meter.measure("palette: what it shows") {
            _ = actions.palette.sections
            _ = actions.palette.highlightedID
        }
    }

    /// Everything that follows the data of the running app: how much one save of a Note sets off.
    @MainActor
    @Test func followers() async throws {
        let commands = self.commands()
        let tracker = TrackerModel(commands: commands)
        tracker.open(.allTasks)
        let notes = NoteListModel(commands: commands, keepsNoteOpen: true)
        let count = NoteCountModel(commands: commands)
        let drafts = DraftListModel(commands: commands)
        let rollover = SprintRolloverSchedule(commands: commands, clock: FixedWallClock(now: Workload.now))
        let notifier = PlannedDateNotifier(
            commands: commands, scheduler: InMemoryNotificationScheduler(),
            clock: FixedWallClock(now: Workload.now), timeStore: InMemoryNotificationTimeStore())
        let following = [
            _Concurrency.Task { await tracker.followUpdates() }, _Concurrency.Task { await notes.follow() },
            _Concurrency.Task { await count.follow() }, _Concurrency.Task { await drafts.followUpdates() },
            _Concurrency.Task { await rollover.run() }, _Concurrency.Task { await notifier.run() }
        ]
        defer { for task in following { task.cancel() } }
        try await quiet(commands)
        let (stretch, note) = (UUID(), Workload.notes[3])
        var text = NoteText.text(of: note)
        try await Meter.measure("app: a Note is saved while writing, with all screens", runs: 3) {
            text += " word"
            _ = try await commands.execute(WriteNote(note: note.id, text: text, stretch: stretch), as: .user)
            try await quiet(commands)
        }
        var isStarted = false
        try await Meter.measure("app: a Task moves, with all screens", runs: 3) {
            isStarted.toggle()
            _ = try await commands.execute(
                MoveTask(task: Workload.tasks[1].id.uuidString, category: isStarted ? .started : .unstarted),
                as: .user)
            try await quiet(commands)
        }
    }

    /// Waits until nothing runs any more: no command for 30 milliseconds. That wait is in every time, not in the CPU
    /// time, which is the number to look at.
    @MainActor
    private func quiet(_ commands: CommandLayer) async throws {
        var last = -1.0
        while true {
            let now = Meter.cpuTime
            if last >= 0, now - last < 2 { return }
            last = now
            try await _Concurrency.Task.sleep(for: .milliseconds(30))
        }
    }
}

/// The adapter's file without the engine, which needs a signed app.
private actor BenchSyncStore: TrackerStore {
    private let disk: SyncFileOnDisk
    private var data: SyncFile?

    init(disk: SyncFileOnDisk) { self.disk = disk }

    private func file() throws -> SyncFile {
        if let data { return data }
        let loaded = try disk.load().file
        data = loaded
        return loaded
    }

    private func save(_ updated: SyncFile) throws {
        var updated = updated
        try disk.save(&updated)
        data = updated
    }

    func load() throws -> [TrackerRecord] { Array(try file().records.values) }

    func apply(_ changes: [TrackerChange]) throws {
        var updated = try file()
        _ = updated.store(changes)
        try save(updated)
    }

    func markAllSent() throws {
        var updated = try file()
        for record in updated.records.values { updated.saved(try CloudKitRecordMapper.makeCKRecord(for: record)) }
        try save(updated)
    }

    /// What every event of the engine leads to, many times in one sync.
    func saveEngineState() throws {
        var updated = try file()
        updated.batchMark()
        try save(updated)
    }

    func remoteChanges() -> AsyncStream<RemoteChanges> { AsyncStream { _ in } }
}

private extension SyncFile {
    /// Stands in for a new state of the engine, which only an engine can make.
    mutating func batchMark() { engineState = nil }
}
