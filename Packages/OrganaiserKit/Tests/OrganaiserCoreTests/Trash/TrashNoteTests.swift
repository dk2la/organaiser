import Foundation
import OrganaiserCore
import Testing

struct TrashNoteTests {
    @Test func deletingANoteMovesItToTrashAndOutOfTheListAndSearch() async throws {
        let commands = makeCommandLayer()
        let note = try await commands.execute(CreateNote(title: "Ideas", body: "Milk shop"), as: .user)
        _ = try await commands.execute(CreateNote(title: "Groceries", body: "Milk"), as: .user)

        _ = try await commands.execute(DeleteNote(note: note.id), as: .user)

        #expect(try await commands.execute(ListNotes(), as: .user).map(\.title) == ["Groceries"])
        #expect(try await commands.execute(ListNotes(text: "milk"), as: .user).map(\.title) == ["Groceries"])
        let trash = try await commands.execute(ListTrash(), as: .user)
        #expect(trash.map(\.readableName) == ["Note “Ideas”"])
        await #expect(throws: CommandError.inTrash("Note “Ideas”")) {
            try await commands.execute(GetNote(note: note.id), as: .user)
        }
    }

    @Test func restoringANoteBringsItBack() async throws {
        let commands = makeCommandLayer()
        let note = try await commands.execute(CreateNote(title: "Ideas", body: "Text"), as: .user)
        _ = try await commands.execute(DeleteNote(note: note.id), as: .user)

        _ = try await commands.execute(RestoreFromTrash(item: note.id), as: .user)

        let details = try await commands.execute(GetNote(note: note.id), as: .user)
        #expect(details.note.body == "Text")
        #expect(try await commands.execute(ListNotes(), as: .user).map(\.title) == ["Ideas"])
    }

    @Test func aNoteDeletedPermanentlyIsGone() async throws {
        let commands = makeCommandLayer()
        let note = try await commands.execute(CreateNote(title: "Ideas"), as: .user)
        _ = try await commands.execute(DeleteNote(note: note.id), as: .user)

        _ = try await commands.execute(DeleteFromTrash(item: note.id), as: .user)

        #expect(try await commands.execute(ListTrash(), as: .user).isEmpty)
        await #expect(throws: CommandError.notFound("The Note")) {
            try await commands.execute(GetNote(note: note.id), as: .user)
        }
    }
}
