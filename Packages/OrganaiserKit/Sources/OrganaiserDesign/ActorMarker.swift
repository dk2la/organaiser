import Foundation
import OrganaiserCore

/// How the Activity log marks who made a change: a pill with the Actor's name and symbol. The user is a
/// neutral "You" pill, an Agent a purple pill with its name (prototype: `.pill` and `.pill.purple`).
public enum ActorMarker {
    /// The pill for an Actor: "You", "Claude (Agent)", or "Agent" when the Agent did not give its name.
    public static func pill(for actor: Actor) -> PillContent {
        switch actor {
        case .user:
            PillContent(text: "You", style: .neutral, systemImage: "person.fill")
        case .agent(let name):
            PillContent(text: agentLabel(name), style: .agent, systemImage: "sparkles")
        }
    }

    private static func agentLabel(_ name: String?) -> String {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return "Agent"
        }
        return "\(name) (Agent)"
    }
}
