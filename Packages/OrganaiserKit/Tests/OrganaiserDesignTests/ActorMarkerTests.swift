import Foundation
@testable import OrganaiserCore
import OrganaiserDesign
import Testing

/// The Activity log marks each change with its Actor: the user and an Agent look different at a glance
/// (prototype: a neutral "You" pill, a purple Agent pill).
struct ActorMarkerTests {
    @Test func theUserAndAnAgentMapToDistinctPills() {
        let user = ActorMarker.pill(for: .user)
        let agent = ActorMarker.pill(for: .agent(name: "Claude"))

        #expect(user.text != agent.text)
        #expect(user.systemImage != agent.systemImage)
        #expect(user.style != agent.style)
    }

    @Test func theUserIsYouOnTheNeutralPill() {
        #expect(ActorMarker.pill(for: .user) == PillContent(text: "You", style: .neutral, systemImage: "person.fill"))
    }

    @Test(arguments: [
        (Actor.agent(name: "Claude"), "Claude (Agent)"),
        (Actor.agent(name: "Claude Code"), "Claude Code (Agent)"),
        (Actor.agent(name: nil), "Agent")
    ])
    func anAgentIsNamedAndOnTheAgentPill(actor: Actor, label: String) {
        #expect(ActorMarker.pill(for: actor) == PillContent(text: label, style: .agent, systemImage: "sparkles"))
    }

    @Test func anAutomaticChangeNamesItsRuleAndLooksLikeNeitherTheUserNorAnAgent() {
        let automatic = ActorMarker.pill(for: .automatic(rule: .sprintRollover))

        #expect(automatic.text == "Sprint rollover (automatic)")
        #expect(automatic.style != ActorMarker.pill(for: .agent(name: "Claude")).style)
        #expect(automatic.systemImage != ActorMarker.pill(for: .user).systemImage)
    }

    @Test func anAgentWithABlankNameIsJustAgent() {
        #expect(ActorMarker.pill(for: .agent(name: "  ")).text == "Agent")
    }

    private func comment(byGitHubUser author: String?, _ actor: Actor) -> TimelineItem {
        let comment = Comment(
            id: UUID(), taskID: UUID(), text: "Same here", actor: actor, createdAt: .distantPast, gitHubAuthor: author)
        return TimelineItem(comment)
    }

    @Test func aCommentFromGitHubNamesItsAuthorThere() {
        let item = comment(byGitHubUser: "octocat", .automatic(rule: .gitHub))
        #expect(ActorMarker.pill(for: item).text == "octocat (GitHub)")
        #expect(ActorMarker.pill(for: item).systemImage != ActorMarker.pill(for: .user).systemImage)
    }

    @Test func anyOtherCommentNamesItsActor() {
        #expect(ActorMarker.pill(for: comment(byGitHubUser: nil, .user)) == ActorMarker.pill(for: .user))
        // GitHub does not always say who wrote it.
        let unknown = comment(byGitHubUser: nil, .automatic(rule: .gitHub))
        #expect(ActorMarker.pill(for: unknown).text == "GitHub (automatic)")
    }
}
