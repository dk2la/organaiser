import Foundation
import OrganaiserCore
import OrganaiserDesign
import Testing

/// What a Task card shows, the same on the board and in search results.
struct TaskCardContentTests {
    private let link = EventLink(externalID: nil, eventID: "e1", title: "Work on it", start: .now, end: .now)

    @Test func aFullTaskShowsKeyPriorityProjectTitleAndPillsInThePrototypesOrder() {
        let task = Fixtures.task(
            priority: .high,
            deadline: Fixtures.day(4),
            plannedDate: Fixtures.today,
            checklist: [
                ChecklistItem(id: UUID(), title: "Sketch", isDone: true),
                ChecklistItem(id: UUID(), title: "Review")
            ],
            eventLinks: [link]
        )

        let content = TaskCardContent(
            task: task, status: Fixtures.toDo, project: Fixtures.project, on: Fixtures.calendarDay
        )

        #expect(content.key == "ORG-12")
        #expect(content.title == "Design the Proposal review sheet")
        #expect(content.priority == PriorityMark(.high))
        #expect(content.project == PillContent(text: "Organaiser", style: .neutral, systemImage: "folder"))
        #expect(content.pills.map(\PillContent.text) == ["Deadline Fri, Dec 18", "Planned Today", "1/2", "Scheduled"])
    }

    @Test func aBareTaskShowsNoPillsAndIsUntriaged() {
        let task = Fixtures.task(key: TaskKey(prefix: "T", number: 41))

        let content = TaskCardContent(task: task, status: Fixtures.backlog, project: nil, on: Fixtures.calendarDay)

        #expect(content.key == "T-41")
        #expect(content.priority == nil)
        #expect(content.project.text == "Untriaged")
        #expect(content.pills.isEmpty)
        #expect(content.earlierKeys == nil)
    }

    @Test func aDoneTaskIsNeverMarkedAndDropsItsPlannedDate() {
        let task = Fixtures.task(deadline: Fixtures.day(-2), plannedDate: Fixtures.today)

        let content = TaskCardContent(task: task, status: Fixtures.done, project: nil, on: Fixtures.calendarDay)

        #expect(content.pills == [PillContent(text: "Deadline Sat, Dec 12", style: .neutral)])
    }

    @Test func searchResultsAddTheStatusPillAndEarlierKeys() {
        let task = Fixtures.task(aliases: [TaskKey(prefix: "T", number: 3), TaskKey(prefix: "WORK", number: 7)])

        let content = TaskCardContent(
            task: task, status: Fixtures.toDo, project: Fixtures.project, on: Fixtures.calendarDay, showsStatus: true
        )

        #expect(content.pills == [PillContent(text: "To Do", style: .neutral)])
        #expect(content.earlierKeys == "was T-3, WORK-7")
    }
}
