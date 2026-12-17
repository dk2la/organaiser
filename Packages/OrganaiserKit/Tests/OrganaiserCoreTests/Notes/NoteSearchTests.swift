import Foundation
import OrganaiserCore
import Testing

struct NoteSearchTests {
    private func makeNotes() async throws -> CommandLayer {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(
            CreateNote(title: "Release plan", body: "Ship on Friday", projectKey: "ORG"), as: .user)
        _ = try await commands.execute(CreateNote(title: "Groceries", body: "Milk, *bread*, Crème fraîche"), as: .user)
        _ = try await commands.execute(CreateNote(title: "Идеи", body: "Купить молоко"), as: .user)
        return commands
    }

    private func titles(_ commands: CommandLayer, _ query: ListNotes) async throws -> Set<String> {
        Set(try await commands.execute(query, as: .user).map(\.title))
    }

    @Test func notesAreFoundByTextInTheirTitle() async throws {
        let commands = try await makeNotes()

        #expect(try await titles(commands, ListNotes(text: "release")) == ["Release plan"])
    }

    @Test func notesAreFoundByTextInTheirBody() async throws {
        let commands = try await makeNotes()

        #expect(try await titles(commands, ListNotes(text: "BREAD")) == ["Groceries"])
        #expect(try await titles(commands, ListNotes(text: "молоко")) == ["Идеи"])
    }

    @Test func searchIgnoresAccentsAndNeedsEveryWord() async throws {
        let commands = try await makeNotes()

        #expect(try await titles(commands, ListNotes(text: "creme milk")) == ["Groceries"])
        #expect(try await titles(commands, ListNotes(text: "milk friday")).isEmpty)
    }

    @Test func blankSearchTextFindsEveryNote() async throws {
        let commands = try await makeNotes()

        #expect(try await titles(commands, ListNotes(text: "  ")).count == 3)
    }

    @Test func searchCombinesWithTheProjectFilter() async throws {
        let commands = try await makeNotes()

        #expect(try await titles(commands, ListNotes(projectKey: "ORG", text: "milk")).isEmpty)
        #expect(try await titles(commands, ListNotes(projectKey: "ORG", text: "ship")) == ["Release plan"])
    }
}
