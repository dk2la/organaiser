import Foundation

/// The LLM boundary of Capture: one call that turns a transcript into tool calls.
/// Production: `OpenRouterCaptureLLM`; tests and previews: `FakeCaptureLLM`.
public protocol CaptureLLM: Sendable {
    func propose(_ request: ProposalRequest) async throws -> [LLMToolCall]
}

/// Everything the LLM gets for one Capture.
public struct ProposalRequest: Hashable, Sendable {
    /// The OpenRouter model id, e.g. `anthropic/claude-haiku-5.5`.
    public var modelID: String
    /// Instructions with the current date, time zone and existing Projects.
    public var instructions: String
    public var transcript: String
    /// The create commands offered as tools.
    public var tools: [LLMTool]
    /// The longest answer.
    public var maxTokens: Int

    public init(
        modelID: String, instructions: String, transcript: String, tools: [LLMTool], maxTokens: Int = 2000
    ) {
        self.modelID = modelID
        self.instructions = instructions
        self.transcript = transcript
        self.tools = tools
        self.maxTokens = maxTokens
    }
}

/// A command offered to the LLM as a function tool.
public struct LLMTool: Hashable, Sendable {
    public var name: String
    public var description: String
    public var parameters: ArgumentSchema

    public init(name: String, description: String, parameters: ArgumentSchema) {
        self.name = name
        self.description = description
        self.parameters = parameters
    }
}

/// One tool call the LLM returned. `arguments` is the JSON text the LLM wrote; it may be invalid.
public struct LLMToolCall: Hashable, Sendable {
    public var name: String
    public var arguments: String

    public init(name: String, arguments: String) {
        self.name = name
        self.arguments = arguments
    }
}

/// Why the LLM call failed. Messages are user-facing English.
public enum CaptureLLMError: Error, Hashable, Sendable, LocalizedError {
    /// No OpenRouter API key is stored.
    case missingAPIKey
    /// OpenRouter answered with an HTTP error; `message` is its explanation if it gave one.
    case http(status: Int, message: String?)
    /// The answer could not be read.
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            "There is no OpenRouter API key. Add yours in Settings."
        case .http(401, _):
            "OpenRouter did not accept the API key. Check it in Settings."
        case .http(402, _):
            "Your OpenRouter account has no credits left."
        case .http(429, _):
            "OpenRouter is rate limiting requests. Try again in a moment."
        case .http(let status, let message):
            "OpenRouter reported an error (\(status))" + (message.map { ": \($0)" } ?? ".")
        case .invalidResponse:
            "OpenRouter sent an answer Organaiser could not read."
        }
    }
}

/// A `CaptureLLM` that answers with scripted tool calls, one reply per call, and remembers
/// the requests it got. Without replies left it returns no tool calls.
///
/// Cleaning up a dictation goes on beside the search for Tasks and has replies of its own.
public actor FakeCaptureLLM: CaptureLLM {
    private var replies: [Result<[LLMToolCall], CaptureLLMError>]
    private var cleanings: [Result<[LLMToolCall], CaptureLLMError>] = []
    private var meanwhile: (@Sendable () async -> Void)?
    /// The requests for Proposals received so far.
    public private(set) var requests: [ProposalRequest] = []
    /// The requests to clean up a dictation received so far.
    public private(set) var cleaningRequests: [ProposalRequest] = []

    public init(replies: [[LLMToolCall]] = []) {
        self.replies = replies.map { .success($0) }
    }

    /// Answers the next request to clean up a dictation, after `meanwhile` is done.
    public func clean(
        with reply: Result<[LLMToolCall], CaptureLLMError>, meanwhile: (@Sendable () async -> Void)? = nil
    ) {
        cleanings.append(reply)
        self.meanwhile = meanwhile
    }

    /// Makes the next call fail with `error` (before any scripted replies).
    public func failNextCall(with error: CaptureLLMError) {
        replies.insert(.failure(error), at: 0)
    }

    /// Adds a reply after the scripted ones.
    public func reply(with calls: [LLMToolCall]) {
        replies.append(.success(calls))
    }

    public func propose(_ request: ProposalRequest) async throws -> [LLMToolCall] {
        if request.tools == [CaptureTools.cleaningTool] {
            cleaningRequests.append(request)
            let work = meanwhile
            meanwhile = nil
            await work?()
            return cleanings.isEmpty ? [] : try cleanings.removeFirst().get()
        }
        requests.append(request)
        guard !replies.isEmpty else { return [] }
        return try replies.removeFirst().get()
    }
}
