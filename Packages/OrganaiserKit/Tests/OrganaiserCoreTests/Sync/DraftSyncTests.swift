import Foundation
import OrganaiserCore
import Testing

/// A draft of a new Task saved in the dialog on one device and finished on the other.
@MainActor
struct DraftSyncTests {
    private let mac = Device()
    private let iPhone = Device(now: Date(timeIntervalSince1970: 1_800_000_060))

    private func dialog(on device: Device, _ start: NewTaskModel.Start = .new()) -> NewTaskModel {
        NewTaskModel(start, commands: device.commands, unfinished: InMemoryUnfinishedTaskStore())
    }

    private func drafts(on device: Device) async throws -> [SavedDraft] {
        try await device.commands.execute(ListDrafts(), as: .user)
    }

    private func save(_ title: String, on device: Device) async {
        let dialog = dialog(on: device)
        dialog.title = title
        dialog.description = "As a list"
        await dialog.saveDraft()
        #expect(dialog.isClosed)
    }

    @Test(arguments: [true, false])
    func aDraftIsFinishedOnTheOtherDevice(startsOnMac: Bool) async throws {
        let (first, second) = startsOnMac ? (mac, iPhone) : (iPhone, mac)
        _ = try await second.board()
        await save("Rep", on: first)
        try await second.waitForUpdate { @Sendable in await deliver(from: first, to: second) }

        let draft = try #require(try await drafts(on: second).first)
        let dialog = dialog(on: second, .draft(draft))
        #expect(dialog.title == "Rep")
        #expect(dialog.description == "As a list")
        dialog.title = "Report"
        await dialog.create()
        #expect(dialog.isClosed)
        #expect(try await drafts(on: second).isEmpty)

        let saved = await second.store.recordsToUpload().map { TrackerChange.save($0) }
        try await first.waitForUpdate { @Sendable in
            let gone = TrackerRecordID(kind: .taskDraft, name: draft.id.uuidString)
            await first.store.receiveRemote(saved + [.delete(gone)])
        }
        #expect(try await drafts(on: first).isEmpty)
        #expect(try await first.commands.execute(GetTask(task: "T-1"), as: .user).task.title == "Report")
    }
}
