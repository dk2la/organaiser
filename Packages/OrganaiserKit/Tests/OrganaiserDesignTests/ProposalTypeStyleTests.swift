import OrganaiserCore
import OrganaiserDesign
import Testing

/// Each Proposal type has its own tint (the card's left edge) and symbol, from the prototype's `.pcard.t-*`.
struct ProposalTypeStyleTests {
    @Test func eachTypeHasItsOwnTintAndSymbol() {
        let styles = ProposalType.allCases.map(\.style)
        #expect(Set(styles.map(\.tint)).count == ProposalType.allCases.count)
        #expect(Set(styles.map(\.symbol)).count == ProposalType.allCases.count)
    }

    @Test(arguments: [
        (ProposalType.task, ColorRole.proposalTask, "checklist", "Task"),
        (.event, .proposalEvent, "calendar", "Event"),
        (.note, .proposalNote, "note.text", "Note"),
        (.project, .proposalProject, "folder", "New Project")
    ])
    func typeMapsToThePrototypeTint(type: ProposalType, tint: ColorRole, symbol: String, label: String) {
        #expect(type.style == ProposalTypeStyle(tint: tint, symbol: symbol, label: label))
    }
}
