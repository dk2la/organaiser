import OrganaiserCore
import OrganaiserDesign
import Testing

/// The Proposal card's look per state, from the prototype's `.pcard`, `.pcard.confirmed`, `.pcard.edited`,
/// `.pcard.discarded` and `.perr`.
struct ProposalCardStyleTests {
    @Test func pendingCardOffersTheActions() {
        let style = ProposalCardStyle.style(state: .pending, hasError: false)
        #expect(style.background == .card)
        #expect(style.border == .separator)
        #expect(style.opacity == 1)
        #expect(style.badge == nil)
        #expect(style.showsActions)
        #expect(!style.showsError)
    }

    @Test(arguments: [
        (ProposalState.confirmed, "Confirmed"),
        (.editedAndConfirmed, "Edited and confirmed")
    ])
    func confirmedCardIsGreenWithASuccessBadge(state: ProposalState, badge: String) {
        let style = ProposalCardStyle.style(state: state, hasError: false)
        #expect(style.background == .proposalConfirmedBackground)
        #expect(style.border == .proposalConfirmed)
        #expect(style.opacity == 1)
        #expect(style.badge == ProposalBadge(title: badge, isSuccess: true))
        #expect(!style.showsActions)
    }

    @Test func discardedCardIsFadedWithANeutralBadge() {
        let style = ProposalCardStyle.style(state: .discarded, hasError: false)
        #expect(style.background == .card)
        #expect(style.border == .separator)
        #expect(style.opacity == 0.45)
        #expect(style.badge == ProposalBadge(title: "Discarded", isSuccess: false))
        #expect(!style.showsActions)
    }

    @Test func failedActionShowsTheErrorAndKeepsTheActions() {
        let style = ProposalCardStyle.style(state: .pending, hasError: true)
        #expect(style.showsError)
        #expect(style.showsActions)
        #expect(style.border == .danger)
        #expect(ProposalCardStyle.errorText == .danger)
    }

    @Test func decidedCardShowsNoStaleError() {
        #expect(!ProposalCardStyle.style(state: .confirmed, hasError: true).showsError)
    }
}
