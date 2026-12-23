import Foundation
import OrganaiserCore
import OrganaiserDesign
import Testing

/// A Status icon shows the category by its shape, and Started Statuses of one set by how full the circle is.
struct StatusMarkTests {
    @Test(arguments: [
        (StatusCategory.backlog, StatusMark.Shape.dashedCircle, ColorRole.trackerStatusIdle),
        (.unstarted, .circle, .trackerStatusIdle),
        (.started, .pie(0.5), .trackerStatusStarted),
        (.completed, .checkmark, .trackerStatusCompleted),
        (.canceled, .cross, .trackerStatusIdle)
    ])
    func eachCategoryHasItsOwnShape(category: StatusCategory, shape: StatusMark.Shape, color: ColorRole) {
        let mark = StatusMark(category)

        #expect(mark == StatusMark(shape: shape, color: color, name: category.name))
    }

    @Test func aStatusKeepsItsOwnName() throws {
        let status = Status(id: UUID(), name: "Ожидание", position: 0, category: .backlog)

        let mark = StatusMark(status, in: [status])

        #expect(mark.name == "Ожидание")
        #expect(mark.shape == .dashedCircle)
    }

    @Test func theOnlyStartedStatusIsHalfFull() {
        #expect(StatusMark(Status.defaults[2], in: Status.defaults).shape == .pie(0.5))
    }

    @Test func startedStatusesFillUpInTheirOrder() {
        let review = started("In Review", position: 7)
        let progress = started("In Progress", position: 1)
        let testing = started("Testing", position: 3)
        let all = [review, progress, testing, Status.defaults[1], Status.defaults[3]]

        #expect(StatusMark(progress, in: all).shape == .pie(0.25))
        #expect(StatusMark(testing, in: all).shape == .pie(0.5))
        #expect(StatusMark(review, in: all).shape == .pie(0.75))
    }

    @Test func statusesOfAnotherProjectDoNotCount() {
        let mine = started("In Progress", position: 1, projectID: UUID())
        let other = started("In Progress", position: 0, projectID: UUID())

        #expect(StatusMark(mine, in: [other, mine]).shape == .pie(0.5))
    }

    private func started(_ name: String, position: Int, projectID: UUID? = nil) -> Status {
        Status(id: UUID(), name: name, position: position, category: .started, projectID: projectID)
    }
}
