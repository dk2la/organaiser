@testable import OrganaiserCore
import Testing

/// What a command changed is found by comparing the data before and after it, one kind of record after the other. A
/// kind that is left out would be shown but never saved. Here because this is where a sample of every kind is.
struct StateChangesTests {
    private let samples = CloudKitRecordMapperTests.samples.filter {
        ![.activityEntry, .connectedAgent].contains($0.id.kind)
    }

    @Test func aNewRecordOfAnyKindIsAChange() {
        let changes = TrackerState(records: samples).changes(since: TrackerState(records: []))

        #expect(changes.allSatisfy { $0.before == nil })
        #expect(Set(changes.compactMap(\.after)) == Set(samples))
        #expect(Set(samples.map(\.id.kind)).count == TrackerRecordID.Kind.allCases.count - 2)
    }

    @Test func aRemovedRecordOfAnyKindIsAChange() {
        let changes = TrackerState(records: []).changes(since: TrackerState(records: samples))

        #expect(changes.allSatisfy { $0.after == nil })
        #expect(Set(changes.compactMap(\.before)) == Set(samples))
    }

    @Test func onlyWhatChangedIsAChange() throws {
        let before = TrackerState(records: samples)
        var after = before
        #expect(after.changes(since: before).isEmpty)

        let task = try #require(samples.lazy.compactMap(\.task).first)
        let note = try #require(samples.lazy.compactMap(\.note).first)
        after.tasks[task.id]?.title = "Renamed"
        after.notes[note.id] = nil

        let changes = after.changes(since: before)
        #expect(changes.map { ($0.before ?? $0.after)?.id.kind } == [.note, .task])
        #expect(changes[1].before == .task(task))
        #expect(changes[1].after?.task?.title == "Renamed")
    }
}
