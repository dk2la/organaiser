import OrganaiserCore

/// How the Activity log marks who made a change: a pill with the Actor's name and symbol. The user is a
/// neutral "You" pill, an Agent a purple pill with its name (prototype: `.pill` and `.pill.purple`).
/// Plain data, so it can be tested without rendering.
public struct ActorMarker: Hashable, Sendable {
    /// "You", "Claude (Agent)", or "Agent" when the Agent did not give its name.
    public var label: String
    /// The SF Symbol shown before the label.
    public var systemImage: String
    /// The pill's fill.
    public var background: ColorRole
    /// The pill's text and symbol color.
    public var foreground: ColorRole

    public init(label: String, systemImage: String, background: ColorRole, foreground: ColorRole) {
        self.label = label
        self.systemImage = systemImage
        self.background = background
        self.foreground = foreground
    }

    /// The marker for an Actor.
    public static func marker(for actor: Actor) -> ActorMarker {
        switch actor {
        case .user:
            ActorMarker(
                label: "You", systemImage: "person.fill",
                background: .pillNeutralBackground, foreground: .pillNeutralText
            )
        case .agent(let name):
            ActorMarker(
                label: agentLabel(name), systemImage: "sparkles",
                background: .pillAgentBackground, foreground: .pillAgentText
            )
        }
    }

    private static func agentLabel(_ name: String?) -> String {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return "Agent"
        }
        return "\(name) (Agent)"
    }
}
