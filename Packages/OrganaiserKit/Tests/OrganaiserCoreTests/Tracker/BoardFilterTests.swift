import Foundation
import OrganaiserCore
import Testing

struct BoardFilterTests {
    private func commandsWithTasks() async throws -> CommandLayer {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateProject(name: "Organaiser", key: "ORG"), as: .user)
        _ = try await commands.execute(CreateProject(name: "Work", key: "WORK"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Sketch", projectKey: "ORG"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Report", projectKey: "WORK"), as: .user)
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)
        return commands
    }

    private func keys(_ board: Board) -> [String] {
        board.columns.flatMap(\.tasks).map(\.key.description)
    }

    @Test func withoutAFilterTheBoardShowsEveryTask() async throws {
        let commands = try await commandsWithTasks()

        let board = try await commands.execute(ListBoard(), as: .user)

        #expect(Set(keys(board)) == ["ORG-1", "WORK-1", "T-1"])
    }

    @Test func theBoardCanShowOneProject() async throws {
        let commands = try await commandsWithTasks()

        let board = try await commands.execute(ListBoard(projectKey: "org"), as: .user)

        #expect(keys(board) == ["ORG-1"])
        #expect(board.columns.map(\.status.name) == ["Backlog", "To Do", "In Progress", "Done", "Canceled"])
    }

    @Test func theBoardCanShowOnlyUntriagedTasks() async throws {
        let commands = try await commandsWithTasks()

        let board = try await commands.execute(ListBoard(untriaged: true), as: .user)

        #expect(keys(board) == ["T-1"])
    }

    @Test func filteringByAnUnknownProjectIsNotFound() async throws {
        let commands = try await commandsWithTasks()

        await #expect(throws: CommandError.notFound("Project XYZ")) {
            try await commands.execute(ListBoard(projectKey: "XYZ"), as: .user)
        }
    }

    @Test func aProjectAndUntriagedTogetherAreRefused() async throws {
        let commands = try await commandsWithTasks()

        let error = await #expect(throws: CommandError.self) {
            try await commands.execute(ListBoard(projectKey: "ORG", untriaged: true), as: .user)
        }

        guard case .validation(field: "untriaged", _) = error else {
            Issue.record("Expected a validation error, got \(String(describing: error))")
            return
        }
    }
}
