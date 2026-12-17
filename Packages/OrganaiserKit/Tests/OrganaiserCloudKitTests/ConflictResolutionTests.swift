import Foundation
@testable import OrganaiserCloudKit
import OrganaiserCore
import Testing

/// What the adapter keeps when this device sends a record another device saved first.
struct ConflictResolutionTests {
    @Test func theRecordThisDeviceIsSendingWins() {
        let id = UUID()
        let created = Date(timeIntervalSinceReferenceDate: 0)
        let mine = Task(id: id, key: TaskKey(prefix: "T", number: 1), title: "Mine",
                        statusID: Status.defaults[0].id, createdAt: created)
        var theirs = mine
        theirs.title = "Theirs"

        #expect(CloudKitTrackerStore.resolve(local: .task(mine), server: .task(theirs)) == .task(mine))
    }

    @Test func theHigherTaskKeyCounterWins() {
        let lower = TrackerRecord.taskKeyCounter(TaskKeyCounter(prefix: "T", lastNumber: 12))
        let higher = TrackerRecord.taskKeyCounter(TaskKeyCounter(prefix: "T", lastNumber: 13))

        #expect(CloudKitTrackerStore.resolve(local: lower, server: higher) == higher)
        #expect(CloudKitTrackerStore.resolve(local: higher, server: lower) == higher)
    }

    @Test func aRecordThatIsNotHereAnyMoreTakesTheServerCopy() {
        let server = TrackerRecord.taskKeyCounter(TaskKeyCounter(prefix: "T", lastNumber: 3))

        #expect(CloudKitTrackerStore.resolve(local: nil, server: server) == server)
    }
}
