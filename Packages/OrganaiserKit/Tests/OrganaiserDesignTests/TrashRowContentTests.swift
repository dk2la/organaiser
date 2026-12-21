import Foundation
import OrganaiserCore
import OrganaiserDesign
import Testing

/// A Trash row shows the item type, its key (monospace, apart from the title) or only the title, and when
/// it was deleted (prototype: Type | key + Title | Deleted).
struct TrashRowContentTests {
    private let deletedAt = Date(timeIntervalSince1970: 1_797_000_000)

    @Test func aTaskShowsItsTypeKeyTitleAndDeletionTime() {
        let entry = TrashEntry(
            id: UUID(), kind: .task, title: "Buy milk", key: "ORG-3", projectKey: "ORG", deletedAt: deletedAt)

        let row = TrashRowContent(entry)

        #expect(row.typeName == "Task")
        #expect(row.key == "ORG-3")
        #expect(row.title == "Buy milk")
        #expect(row.context == "in ORG")
        #expect(row.deletedAt == deletedAt)
    }

    @Test func aNoteHasNoKey() {
        let entry = TrashEntry(id: UUID(), kind: .note, title: "Ideas", deletedAt: deletedAt)

        let row = TrashRowContent(entry)

        #expect(row.typeName == "Note")
        #expect(row.key == nil)
        #expect(row.title == "Ideas")
        #expect(row.context == nil)
    }

    @Test(arguments: [
        (3, 1, "with 3 Tasks, 1 Note"),
        (1, 0, "with 1 Task, 0 Notes")
    ])
    func aProjectSaysWhatCameWithIt(tasks: Int, notes: Int, context: String) {
        let entry = TrashEntry(
            id: UUID(), kind: .project, title: "Organaiser", key: "ORG", deletedAt: deletedAt,
            taskCount: tasks, noteCount: notes)

        let row = TrashRowContent(entry)

        #expect(row.typeName == "Project")
        #expect(row.key == "ORG")
        #expect(row.context == context)
    }

    @Test func eachTypeHasItsOwnSymbol() {
        let symbols = TrashEntry.Kind.allCases.map {
            TrashRowContent(TrashEntry(id: UUID(), kind: $0, title: "x", deletedAt: deletedAt)).systemImage
        }

        #expect(Set(symbols).count == TrashEntry.Kind.allCases.count)
    }
}
