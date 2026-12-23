import Foundation
import OrganaiserCore
import OrganaiserDesign
import Testing

/// How the Task page and the property menus show a property: an icon and its value, no caption.
struct TaskPropertyContentTests {
    private let statuses = Status.defaults

    private func content(
        _ property: EditableProperty, _ task: Task, status: Int = 1, project: Project? = nil
    ) -> TaskPropertyContent? {
        TaskPropertyContent(
            property, of: TaskDetails(task: task, status: statuses[status]), in: statuses, project: project,
            on: Fixtures.calendarDay)
    }

    @Test func aValueNeedsNoCaptionButVoiceOverSaysWhatItIs() throws {
        let task = Fixtures.task(
            priority: .high, deadline: Fixtures.day(1), plannedDate: Fixtures.today)

        let status = try #require(content(.status, task))
        #expect(status.text == statuses[1].name)
        #expect(status.icon == .status(StatusMark(statuses[1], in: statuses)))
        #expect(status.spoken == "Status: \(statuses[1].name)")
        let priority = try #require(content(.priority, task))
        #expect(priority.text == "High")
        #expect(priority.icon == .priority(.high))
        let project = try #require(content(.project, task, project: Fixtures.project))
        #expect(project.text == Fixtures.project.name)
        #expect(project.icon == .symbol("folder"))
        #expect(try #require(content(.plannedDate, task)).text == "Today")
        #expect(try #require(content(.deadline, task)).text == "Tomorrow")
        #expect(try #require(content(.deadline, task)).spoken == "Deadline: tomorrow")
    }

    @Test func labelsShowTheirColorsAndVoiceOverReadsEveryName() throws {
        let labels = [("Bug", LabelColor.red), ("Idea", .blue)].map {
            TaskLabel(id: UUID(), name: $0.0, color: $0.1, createdAt: Date(timeIntervalSince1970: 0))
        }
        func content(_ labels: [TaskLabel]) -> TaskPropertyContent? {
            TaskPropertyContent(
                .labels, of: TaskPropertyValues(status: statuses[0], labels: labels, agent: "Claude"), in: statuses,
                on: Fixtures.calendarDay)
        }

        #expect(content([]) == nil)
        #expect(content([labels[0]])?.text == "Bug")
        #expect(content([labels[0]])?.icon == .labels([.red]))
        let both = try #require(content(labels))
        #expect(both.text == "2 labels")
        #expect(both.icon == .labels([.red, .blue]))
        #expect(both.spoken == "Labels: Bug, Idea")
    }

    @Test func whatIsNotSetHasNoContent() {
        let task = Fixtures.task(priority: nil)
        #expect(content(.priority, task) == nil)
        #expect(content(.project, task) == nil)
        #expect(content(.plannedDate, task) == nil)
        #expect(content(.deadline, task) == nil)
    }

    @Test func onlyAnOpenTaskMarksItsDeadline() {
        let task = Fixtures.task(deadline: Fixtures.day(-1), plannedDate: Fixtures.day(-1))
        #expect(content(.deadline, task)?.color == .trackerDateDue)
        #expect(content(.plannedDate, task)?.color == .text)
        #expect(content(.deadline, task, status: 3)?.color == .text)
        // Unlike a row, the page still shows when a closed Task was planned.
        #expect(content(.plannedDate, task, status: 3)?.text == "Yesterday")
    }

    @MainActor
    @Test func aStatusKeepsItsIconWhileTheMenuIsFiltered() throws {
        let review = Status(id: UUID(), name: "In Review", position: 3, category: .started)
        let menu = PropertyMenuModel.status(statuses + [review], current: nil)
        menu.text = "review"
        let entry = try #require(menu.entries.first)
        #expect(TaskPropertyIcon(entry.choice, statuses: menu.statuses)
            == .status(StatusMark(review, in: statuses + [review])))
    }

    @Test func thePageShowsPropertiesBesideTheTextOnlyWithEnoughRoom() {
        #expect(TaskPageMetrics.showsSidebar(width: 1000))
        #expect(!TaskPageMetrics.showsSidebar(width: 560))
    }
}
