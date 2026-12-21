import OrganaiserCore
import OrganaiserDesign
import Testing

/// The Activity log marks each change with its Actor: the user and an Agent look different at a glance
/// (prototype: a neutral "You" pill, a purple Agent pill).
struct ActorMarkerTests {
    @Test func theUserAndAnAgentMapToDistinctMarkers() {
        let user = ActorMarker.marker(for: .user)
        let agent = ActorMarker.marker(for: .agent(name: "Claude"))

        #expect(user.label != agent.label)
        #expect(user.systemImage != agent.systemImage)
        #expect(user.pill != agent.pill)
    }

    @Test func theUserIsYouOnTheNeutralPill() {
        let marker = ActorMarker.marker(for: .user)

        #expect(marker.label == "You")
        #expect(marker.pill == .neutral)
    }

    @Test(arguments: [
        (Actor.agent(name: "Claude"), "Claude (Agent)"),
        (Actor.agent(name: "Claude Code"), "Claude Code (Agent)"),
        (Actor.agent(name: nil), "Agent")
    ])
    func anAgentIsNamedAndOnTheAgentPill(actor: Actor, label: String) {
        let marker = ActorMarker.marker(for: actor)

        #expect(marker.label == label)
        #expect(marker.systemImage == "sparkles")
        #expect(marker.pill == .agent)
    }

    @Test func anAgentWithABlankNameIsJustAgent() {
        #expect(ActorMarker.marker(for: .agent(name: "  ")).label == "Agent")
    }
}
