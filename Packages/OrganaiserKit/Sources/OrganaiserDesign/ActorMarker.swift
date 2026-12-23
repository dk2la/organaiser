import Foundation
import OrganaiserCore

/// How the Activity log marks who made a change: a pill with the Actor's name and symbol. The user is a
/// neutral "You" pill, an Agent a purple pill with its name (prototype: `.pill` and `.pill.purple`), and
/// an automatic change a neutral pill with its rule.
public enum ActorMarker {
    /// The pill for an Actor: "You", "Claude (Agent)", "Agent" when the Agent did not give its name, or
    /// "GitHub (automatic)".
    public static func pill(for actor: Actor) -> PillContent {
        switch actor {
        case .user:
            PillContent(text: "You", style: .neutral, systemImage: "person.fill")
        case .agent(let name):
            PillContent(text: agentLabel(name), style: .agent, systemImage: "sparkles")
        case .automatic(let rule):
            PillContent(text: "\(rule.name) (automatic)", style: .neutral, systemImage: "gearshape")
        }
    }

    /// The pill for whoever wrote a Comment or made a change. A Comment from GitHub was brought by an automatic change
    /// but is the word of a person there: "octocat (GitHub)".
    public static func pill(for item: TimelineItem) -> PillContent {
        guard let author = item.gitHubAuthor?.trimmingCharacters(in: .whitespacesAndNewlines), !author.isEmpty
        else { return pill(for: item.actor) }
        return PillContent(text: "\(author) (GitHub)", style: .neutral, systemImage: "person")
    }

    private static func agentLabel(_ name: String?) -> String {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return "Agent"
        }
        return "\(name) (Agent)"
    }
}
