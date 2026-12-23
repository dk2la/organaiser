import Foundation
import OrganaiserCore
import Testing

/// iCloud stores dates in milliseconds, and the Activity log has them as they were made.
struct UndoSyncedChangeTests {
    /// A date between two milliseconds, as earlier versions made them.
    private static let precise = Date(timeIntervalSinceReferenceDate: 800_000_000.123_678)

    @Test(arguments: [FloatingPointRoundingRule.down, .toNearestOrEven])
    func aChangeWhoseDatesWereShortenedOnTheWayCanBeUndone(rounding: FloatingPointRoundingRule) async throws {
        let mac = Device(now: Self.precise), iPhone = Device(now: Self.precise + 60)
        _ = try await mac.commands.execute(CreateTask(title: "Ship"), as: .user)
        let records = try await mac.store.load().map { record in
            guard case .task(var task) = record else { return record }
            let milliseconds = (task.createdAt.timeIntervalSince1970 * 1000).rounded(rounding)
            task.createdAt = Date(timeIntervalSince1970: milliseconds / 1000)
            return .task(task)
        }
        await iPhone.store.receiveRemote(records.map { .save($0) })

        try await iPhone.commands.execute(UndoChange(entryID: try await iPhone.commands.lastEntry().id), as: .user)

        #expect(try await iPhone.taskTitles().isEmpty)
    }

    @Test func theClockCountsInMilliseconds() {
        for _ in 1...100 {
            let now = SystemWallClock().now
            let milliseconds = (now.timeIntervalSince1970 * 1000).rounded()
            #expect(Date(timeIntervalSince1970: milliseconds / 1000) == now)
        }
    }
}
