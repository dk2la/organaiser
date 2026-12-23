import OrganaiserCore
import OrganaiserDesign
import Testing

/// The Status pill, in the list of a Project's Tasks.
struct TaskPillTests {
    @Test(arguments: [Fixtures.backlog, Fixtures.toDo, Fixtures.canceled])
    func aStatusIsANeutralPill(status: Status) {
        #expect(PillContent.status(status) == PillContent(text: status.name, style: .neutral))
    }

    @Test func theDoneStatusIsTheGreenPill() {
        #expect(PillContent.status(Fixtures.done) == PillContent(text: "Done", style: .success))
    }
}
