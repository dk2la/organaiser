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

    private func keys(_ board: ViewResult) -> [String] {
        board.groups.flatMap(\.tasks).map(\.key.description)
    }

    @Test func withoutAFilterTheBoardShowsEveryTask() async throws {
        let commands = try await commandsWithTasks()

        let board = try await commands.execute(ListTasks(.board()), as: .user)

        #expect(Set(keys(board)) == ["ORG-1", "WORK-1", "T-1"])
    }

    @Test func theBoardCanShowOneProject() async throws {
        let commands = try await commandsWithTasks()

        let board = try await commands.execute(ListTasks(.board(.project("org"))), as: .user)

        #expect(keys(board) == ["ORG-1"])
        #expect(board.groups.map(\.name) == ["Backlog", "To Do", "In Progress", "Done", "Canceled"])
    }

    @Test func theBoardCanShowOnlyUntriagedTasks() async throws {
        let commands = try await commandsWithTasks()

        let board = try await commands.execute(ListTasks(.board(.project(nil))), as: .user)

        #expect(keys(board) == ["T-1"])
    }
}
