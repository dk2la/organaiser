/// An LLM available through OpenRouter for turning a Capture transcript into Proposals.
public struct LLMModel: Identifiable, Equatable, Sendable {
    /// The OpenRouter model id, e.g. `anthropic/claude-haiku-5.5`.
    public let id: String
    public let name: String
    /// Free models may be served by providers that log or train on prompts.
    public let isFree: Bool

    public init(id: String, name: String, isFree: Bool) {
        self.id = id
        self.name = name
        self.isFree = isFree
    }

    /// Claude Haiku, the default model for Capture (ADR 0003).
    public static let defaultID = "anthropic/claude-haiku-5.5"

    /// Offered before OpenRouter's model list has loaded, or when it cannot be loaded.
    public static let builtIn: [LLMModel] = [
        LLMModel(id: defaultID, name: "Anthropic: Claude Haiku 5.5", isFree: false),
        LLMModel(id: "anthropic/claude-haiku-4.5", name: "Anthropic: Claude Haiku 4.5", isFree: false)
    ]

    /// OpenRouter marks free variants with a `:free` suffix.
    public static func looksFree(id: String) -> Bool {
        id.hasSuffix(":free")
    }
}
