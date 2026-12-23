import Foundation
import OrganaiserCore

/// Sprints of the Project ORG on one device, whose clock and time zone a test sets. It starts on Monday,
/// 14 December 2026.
/// Several beds sync through `SprintBed.meet`.
final class SprintBed {
    let clock: MovableWallClock
    let store: InMemoryTrackerStore
    let commands: CommandLayer
    private var isFetching = false
    /// What the other device knows already, for `changedRecords`.
    private var shared: [TrackerRecordID: TrackerRecord] = [:]

    init(
        _ time: Date = day(0, hour: 10), in timeZone: TimeZone = testTimeZone,
        store: InMemoryTrackerStore = InMemoryTrackerStore()
    ) {
        clock = MovableWallClock(now: time, timeZone: timeZone)
        self.store = store
        commands = CommandLayer(store: store, clock: clock)
    }

    /// A Project ORG with sprints of one week from Monday, 14 December, numbered from 1.
    static func weekly(_ settings: SetUpSprints? = nil) async throws -> SprintBed {
        let bed = SprintBed()
        try await bed.run(CreateProject(name: "Organaiser", key: "ORG"))
        try await bed.run(settings ?? SetUpSprints(projectKey: "ORG", isOn: true, weeks: 1, startDay: .monday))
        return bed
    }

    @discardableResult
    func run<C: Command>(_ command: C, as actor: Actor = .user) async throws -> C.Output {
        clock.now.addTimeInterval(1)
        return try await commands.execute(command, as: actor)
    }

    /// Creates a Task in ORG.
    func task(
        _ title: String, sprint: String? = nil, _ category: StatusCategory = .unstarted, estimate: Int? = nil
    ) async throws {
        try await run(CreateTasks([NewTask(title: title, fields: TaskFields(
            projectKey: "ORG", category: category, estimate: estimate, sprint: sprint))]))
    }

    @discardableResult
    func update(_ task: String, _ fields: TaskFields, clear: [ClearableTaskField]? = nil) async throws -> Task {
        try await run(UpdateTasks([TaskUpdate(task: task, fields: fields, clear: clear)]))[0]
    }

    func move(_ task: String, to category: StatusCategory) async throws {
        try await run(MoveTask(task: task, category: category))
    }

    func undo() async throws { try await run(UndoLastChange()) }

    func sprints() async throws -> [SprintDetails] {
        try await commands.execute(ListSprints(projectKey: "ORG"), as: .user).sprints
    }

    /// The sprints, e.g. "1 current 2026-12-14 – 2026-12-20".
    func outline() async throws -> [String] {
        try await sprints().map(\.sprint).map { "\($0.number) \($0.phase.rawValue) \($0.startDay) – \($0.endDay)" }
    }

    /// The number of the sprint the Task shows; nil for none.
    func sprint(of task: String) async throws -> Int? {
        try await commands.execute(GetTask(task: task), as: .user).sprint?.number
    }

    /// The same for the Tasks ORG-1 and so on.
    func sprints(ofTasks numbers: Int...) async throws -> [Int?] {
        var result: [Int?] = []
        for number in numbers { result.append(try await sprint(of: "ORG-\(number)")) }
        return result
    }

    func numbers(_ sprint: Int) async throws -> SprintNumbers? {
        try await sprints().first { $0.sprint.number == sprint }?.numbers
    }

    func result(_ sprint: Int) async throws -> SprintResult? {
        try await store.load().compactMap { record in
            if case .sprintResult(let result) = record, result.number == sprint { result } else { nil }
        }.first
    }

    func rollovers() async throws -> [ActivityEntry] {
        try await commands.execute(ListActivityLog(actor: .automatic), as: .user)
    }

    /// The message of the error that `body` throws.
    func message(_ body: () async throws -> Void) async -> String? {
        do {
            try await body()
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

// MARK: - Two devices

extension SprintBed {
    /// Another device with the same data, which has fetched everything.
    func otherDevice(in timeZone: TimeZone? = nil) async throws -> SprintBed {
        let other = SprintBed(clock.now, in: timeZone ?? clock.timeZone)
        await other.store.receiveRemote(try await store.load().map { .save($0) })
        await store.receiveRemote([])
        _ = try await other.sprints()
        for bed in [self, other] { try await bed.remember() }
        return other
    }

    private func remember() async throws {
        shared = Dictionary(uniqueKeysWithValues: try await store.load().map { ($0.id, $0) })
    }

    /// The records this device changed since both had the same.
    func changedRecords() async throws -> [TrackerRecord] {
        try await store.load().filter { shared[$0.id] != $0 }
    }

    /// Both devices come online, `first` before `second`. Where both changed a record, the last one to send wins, but
    /// for what a device recorded by itself: there the first one wins (as in `SyncFile`).
    static func meet(_ first: SprintBed, _ second: SprintBed) async throws {
        let kinds: Set<TrackerRecordID.Kind> = [.sprintResult, .activityEntry]
        let early = try await first.changedRecords(), late = try await second.changedRecords()
        let sent = Set(late.map(\.id))
        let given = Set(early.map(\.id).filter { kinds.contains($0.kind) })
        try await second.receive(early.filter { !sent.contains($0.id) || given.contains($0.id) })
        try await first.receive(late.filter { !given.contains($0.id) })
        for bed in [first, second] { try await bed.commands.rollOverSprints() }
        // What they corrected meets too.
        try await second.receive(try await first.store.load())
        for bed in [first, second] { try await bed.remember() }
    }

    func receive(_ records: [TrackerRecord], isComplete: Bool = true) async throws {
        let updates = await commands.updates()
        await store.receiveRemote(records.map { .save($0) }, isComplete: isComplete)
        // The end of a fetch is told too.
        defer { isFetching = !isComplete }
        guard !records.isEmpty || isFetching && isComplete else { return }
        var iterator = updates.makeAsyncIterator()
        _ = await iterator.next()
    }
}

/// A clock that a test sets to any time and time zone.
final class MovableWallClock: WallClock, @unchecked Sendable {
    var now: Date
    var timeZone: TimeZone
    let firstWeekday = 2
    let locale = Locale(identifier: "en_US")

    init(now: Date, timeZone: TimeZone) {
        self.now = now
        self.timeZone = timeZone
    }
}
