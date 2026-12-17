import Foundation
import OrganaiserCore
import Testing

struct EditTaskTests {
    @Test func theUserAddsADescriptionToATask() async throws {
        let commands = makeCommandLayer()
        _ = try await commands.execute(CreateTask(title: "Buy milk"), as: .user)

        try await commands.execute(EditTask(task: "T-1", description: "Oat milk, 2 litres"), as: .user)

        let details = try await commands.execute(GetTask(task: "T-1"), as: .user)
        #expect(details.task.description == "Oat milk, 2 litres")
        #expect(details.task.title == "Buy milk")
    }
}
