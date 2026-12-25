import Foundation
import OrganaiserCore
@testable import OrganaiserDesign
import Testing

struct EpicContentTests {
    @Test func progressIsWrittenInTasksOrPoints() {
        let tasks = ProgressContent(TaskProgress(completed: 3, total: 8))
        #expect(tasks.short == "3/8")
        #expect(tasks.text == "3 of 8 Tasks")
        #expect(tasks.spoken == "3 of 8 Tasks completed")
        #expect(tasks.fraction == 0.375)
        #expect(ProgressContent(TaskProgress(completed: 5, total: 13, isInPoints: true)).text == "5 of 13 points")
        #expect(ProgressContent(TaskProgress(completed: 0, total: 1)).text == "0 of 1 Task")
    }

    @Test func almostDoneIsNotAHundredPercent() {
        #expect(ProgressContent(TaskProgress(completed: 299, total: 300)).percent() == "99%")
        #expect(ProgressContent(TaskProgress(completed: 300, total: 300)).percent() == "100%")
    }

    @Test func everyStateHasTheShapeOfItsStatusCategory() {
        #expect(StatusMark(epic: EpicState.backlog).shape == .dashedCircle)
        #expect(StatusMark(epic: EpicState.planned).shape == .circle)
        #expect(StatusMark(epic: EpicState.planned).name == "Planned")
        #expect(StatusMark(epic: EpicState.inProgress).shape == .pie(0.5))
        #expect(StatusMark(epic: EpicState.completed).shape == .checkmark)
        #expect(StatusMark(epic: EpicState.canceled).shape == .cross)
    }
}
