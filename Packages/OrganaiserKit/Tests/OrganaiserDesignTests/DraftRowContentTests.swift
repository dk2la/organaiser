import Foundation
import OrganaiserCore
import OrganaiserDesign
import Testing

struct DraftRowContentTests {
    private func content(_ task: NewTask, dropped: [String] = []) throws -> DraftRowContent {
        let json: [String: Any] = [
            "id": UUID().uuidString, "dropped": dropped, "createdAt": 0, "updatedAt": 60,
            "task": try JSONSerialization.jsonObject(with: JSONEncoder().encode(task))
        ]
        return DraftRowContent(
            try JSONDecoder().decode(SavedDraft.self, from: JSONSerialization.data(withJSONObject: json)))
    }

    @Test func aRowShowsWhatIsWritten() throws {
        let row = try content(NewTask(
            title: "Report", fields: TaskFields(projectKey: "ORG", description: "For the board\n\nIn March"),
            subtasks: [NewTask(title: "Numbers"), NewTask(title: "Text")]))
        #expect(row.title == "Report")
        #expect(row.projectKey == "ORG")
        #expect(row.detail == "For the board · 2 subtasks")
        #expect(row.leftOut == nil)
        #expect(row.changedAt == Date(timeIntervalSinceReferenceDate: 60))
    }

    @Test func aDraftWithoutATitleSaysSo() throws {
        let row = try content(NewTask(title: "", fields: TaskFields(description: "Ask Anna")))
        #expect(row.title == "Untitled")
        #expect(row.detail == "Ask Anna")
    }

    @Test func aRowNamesWhatIsGone() throws {
        let row = try content(NewTask(title: "Report"), dropped: ["labels", "plannedDate"])
        #expect(row.detail == nil)
        #expect(row.leftOut == "Left out: Labels, Planned date")
    }
}
