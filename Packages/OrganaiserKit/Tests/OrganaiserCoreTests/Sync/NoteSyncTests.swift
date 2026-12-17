import Foundation
import OrganaiserCore
import Testing

struct NoteSyncTests {
    @Test func aNoteWrittenOnOneDeviceAppearsOnTheOtherWithItsEdits() async throws {
        let mac = Device()
        let iPhone = Device()
        _ = try await iPhone.board()

        let note = try await mac.commands.execute(CreateNote(title: "Roadmap", body: "v1"), as: .user)
        _ = try await mac.commands.execute(EditNote(note: note.id, body: "## v2"), as: .user)
        try await iPhone.waitForUpdate { await deliver(from: mac, to: iPhone) }

        let synced = try await iPhone.commands.execute(GetNote(note: note.id), as: .user)
        #expect(synced.note.body == "## v2")
        #expect(try await iPhone.commands.execute(ListNotes(text: "v2"), as: .user).map(\.id) == [note.id])
    }
}
