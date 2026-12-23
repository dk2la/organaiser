import Foundation
import OrganaiserCore
import Testing

/// What happened at the same moment is told in the same order on every device.
struct TimelineOrderTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    /// Another device's log: at one moment the Task moved to "In Progress" and back ten times, and "In Progress" was
    /// renamed in between. What the moves are told to be depends on the order of the entries.
    private static let records: [TrackerRecord] = {
        let backlog = Status.defaults[0], started = Status.defaults[2]
        var task = Task(
            id: UUID(), key: TaskKey(prefix: "T", number: 1), title: "Plan", statusID: backlog.id, createdAt: start)
        var status = started
        var entries: [ActivityEntry] = []
        func log(_ before: TrackerRecord, _ after: TrackerRecord) {
            entries.append(ActivityEntry(
                id: UUID(), time: start.addingTimeInterval(60), actor: .user, commandName: "test", arguments: "{}",
                changes: [RecordChange(before: before, after: after)]))
        }
        for number in 1...10 {
            var moved = task
            moved.statusID = task.statusID == backlog.id ? started.id : backlog.id
            log(.task(task), .task(moved))
            task = moved
            var renamed = status
            renamed.name = "Name \(number)"
            log(.status(status), .status(renamed))
            status = renamed
        }
        let others = Status.defaults.filter { $0.id != started.id }.map(TrackerRecord.status)
        return others + [.status(status), .task(task)] + entries.map(TrackerRecord.activityEntry)
    }()

    private let clock = FixedWallClock(now: start.addingTimeInterval(3_600))

    private func story(_ commands: CommandLayer) async throws -> [String] {
        try await commands.execute(ListTaskTimeline(task: "T-1", limit: 100), as: .user).items.map(\.text)
    }

    @Test func twoDevicesTellTheSameAfterLoading() async throws {
        let one = try await story(CommandLayer(store: OrderedStore(records: Self.records), clock: clock))
        let other = try await story(CommandLayer(store: OrderedStore(records: Self.records.reversed()), clock: clock))
        #expect(one.count == 10)
        #expect(one == other)
    }

    @Test func twoDevicesTellTheSameWhateverArrivedFirst() async throws {
        var stories: [[String]] = []
        for records in [Self.records, Self.records.reversed()] {
            let store = InMemoryTrackerStore()
            let commands = CommandLayer(store: store, clock: clock)
            _ = try await commands.execute(ListProjects(), as: .user)  // Loads the data.
            var updates = await commands.updates().makeAsyncIterator()
            await store.receiveRemote(records.map { .save($0) })
            _ = await updates.next()
            stories.append(try await story(commands))
        }
        #expect(stories[0].count == 10)
        #expect(stories[0] == stories[1])
    }

    @Test func pullRequestsLinkedAtOnceAreToldByNumber() async throws {
        let bed = try await GitHubBed()
        let numbers = [44, 9, 101, 38, 41, 12]
        let pullRequests = try numbers.map { try bed.pullRequest($0, title: "Part", branch: "work-1-\($0)", minute: 5) }
        await bed.gitHub.set(pullRequests, in: GitHubBed.repository)
        try await bed.refresh()

        let items = try await bed.commands.execute(ListTaskTimeline(task: "WORK-1", limit: 10), as: .user).items

        let text = try #require(items.map(\.text).first { $0.contains("inked pull request") })
        let told = text.matches(of: /inked pull request #(\d+)/).compactMap { Int($0.1) }
        #expect(told == numbers.sorted())
    }
}

/// Loads the records in exactly this order; a real store gives them in any.
private struct OrderedStore: TrackerStore {
    let records: [TrackerRecord]

    func load() async throws -> [TrackerRecord] { records }
    func apply(_ changes: [TrackerChange]) async throws {}
    func remoteChanges() async -> AsyncStream<RemoteChanges> { AsyncStream { _ in } }
}
