import Foundation
import OrganaiserCore

/// How the Activity log marks who made a change: a pill with the Actor's name and symbol. The user is a
/// neutral "You" pill, an Agent a purple pill with its name (prototype: `.pill` and `.pill.purple`).
/// Plain data, so it can be tested without rendering.
public struct ActorMarker: Hashable, Sendable {
    /// "You", "Claude (Agent)", or "Agent" when the Agent did not give its name.
    public var label: String
    /// The SF Symbol shown before the label.
    public var systemImage: String
    /// The pill's colors.
    public var pill: PillStyle

    public init(label: String, systemImage: String, pill: PillStyle) {
        self.label = label
        self.systemImage = systemImage
        self.pill = pill
    }

    /// The marker for an Actor.
    public static func marker(for actor: Actor) -> ActorMarker {
        switch actor {
        case .user:
            ActorMarker(label: "You", systemImage: "person.fill", pill: .neutral)
        case .agent(let name):
            ActorMarker(label: agentLabel(name), systemImage: "sparkles", pill: .agent)
        }
    }

    private static func agentLabel(_ name: String?) -> String {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return "Agent"
        }
        return "\(name) (Agent)"
    }
}

public extension Pill {
    /// The Activity log's Actor pill.
    init(_ marker: ActorMarker) {
        self.init(marker.label, style: marker.pill, systemImage: marker.systemImage)
    }
}
