import Foundation
import OrganaiserCore
import Testing

struct StatusEditingTests {
    static let backlog = Status.defaults[0].id
    static let toDo = Status.defaults[1].id
    static let inProgress = Status.defaults[2].id
    static let onHold = Status.defaults[3].id
    static let done = Status.defaults[4].id

    @Test func aNewStatusIsAddedBeforeDone() async throws {
        let commands = makeCommandLayer()

        let review = try await commands.execute(CreateStatus(name: " Review "), as: .user)

        #expect(review.name == "Review")
        let names = try await commands.execute(ListStatuses(), as: .user).map(\.name)
        #expect(names == ["Backlog", "To Do", "In Progress", "On Hold", "Review", "Done"])
    }
}
