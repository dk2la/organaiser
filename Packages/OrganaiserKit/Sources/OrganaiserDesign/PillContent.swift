/// What one pill shows: its text, style, optional SF Symbol and VoiceOver label. Plain data, so every
/// mapping to a pill (Task pills, Capture status, Actor, Proposal badge) can be tested without rendering;
/// `Pill` shows it.
public struct PillContent: Hashable, Sendable {
    public var text: String
    public var style: PillStyle
    public var systemImage: String?
    /// What VoiceOver reads when the text alone is too short; nil reads the text.
    public var accessibilityLabel: String?

    public init(text: String, style: PillStyle, systemImage: String? = nil, accessibilityLabel: String? = nil) {
        self.text = text
        self.style = style
        self.systemImage = systemImage
        self.accessibilityLabel = accessibilityLabel
    }
}
