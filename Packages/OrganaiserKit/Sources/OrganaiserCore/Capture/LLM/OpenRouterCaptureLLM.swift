import Foundation

/// The production `CaptureLLM`: one OpenRouter chat completion with the create commands as
/// function tools. The API key is read from the `SecretStore` at call time and never logged.
/// Not unit-tested over the network; the request and answer formats are (`urlRequest`, `toolCalls`).
public struct OpenRouterCaptureLLM: CaptureLLM {
    public static let endpoint = URL(string: "https://openrouter.ai/api/v1/chat/completions")!

    private let secrets: any SecretStore
    private let session: URLSession

    public init(secrets: any SecretStore, session: URLSession = .shared) {
        self.secrets = secrets
        self.session = session
    }

    public func propose(_ request: ProposalRequest) async throws -> [LLMToolCall] {
        guard let key = try secrets.secret(for: .openRouter), !key.isEmpty else {
            throw CaptureLLMError.missingAPIKey
        }
        let (data, response) = try await session.data(for: Self.urlRequest(for: request, apiKey: key))
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Self.error(status: http.statusCode, body: data)
        }
        return try Self.toolCalls(from: data)
    }

    /// The HTTP request for one Capture.
    public static func urlRequest(for request: ProposalRequest, apiKey: String) throws -> URLRequest {
        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        // Nothing arrives before the whole answer is written, and a long one takes its time.
        urlRequest.timeoutInterval = max(60, Double(request.maxTokens) / 30)
        urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("Organaiser", forHTTPHeaderField: "X-Title")
        let body: [String: Any] = [
            "model": request.modelID,
            "messages": [
                ["role": "system", "content": request.instructions],
                ["role": "user", "content": request.transcript]
            ],
            "tools": request.tools.map { tool in
                [
                    "type": "function",
                    "function": [
                        "name": tool.name,
                        "description": tool.description,
                        "parameters": jsonSchema(tool.parameters)
                    ] as [String: Any]
                ] as [String: Any]
            },
            // "auto", not "required": a transcript with nothing to do should give no Proposals.
            "tool_choice": "auto",
            "parallel_tool_calls": true,
            "max_tokens": request.maxTokens,
            // Skip providers that store or train on prompts: transcripts are personal data.
            "provider": ["data_collection": "deny"]
        ]
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
        return urlRequest
    }

    /// The tool calls of a chat completion answer; none when the model only wrote text.
    public static func toolCalls(from data: Data) throws -> [LLMToolCall] {
        let answer: ChatAnswer
        do {
            answer = try JSONDecoder().decode(ChatAnswer.self, from: data)
        } catch {
            throw CaptureLLMError.invalidResponse
        }
        guard let message = answer.choices.first?.message else { throw CaptureLLMError.invalidResponse }
        return (message.toolCalls ?? []).map { LLMToolCall(name: $0.function.name, arguments: $0.function.arguments) }
    }

    /// The error for an HTTP failure, with OpenRouter's message when the body has one.
    public static func error(status: Int, body: Data) -> CaptureLLMError {
        let message = (try? JSONDecoder().decode(ErrorAnswer.self, from: body))?.error.message
        return .http(status: status, message: message)
    }

    /// An `ArgumentSchema` as a JSON Schema object for a function tool's `parameters`.
    static func jsonSchema(_ schema: ArgumentSchema) -> [String: Any] {
        var result = inlineJSONSchema(schema)
        let definitions = schema.definitions
        if !definitions.isEmpty { result["$defs"] = definitions.mapValues(inlineJSONSchema) }
        return result
    }

    private static func inlineJSONSchema(_ schema: ArgumentSchema) -> [String: Any] {
        switch schema {
        case .string(let format):
            var result: [String: Any] = ["type": "string"]
            if let format { result["format"] = format }
            return result
        case .integer: return ["type": "integer"]
        case .number: return ["type": "number"]
        case .boolean: return ["type": "boolean"]
        case .oneOf(let values): return ["type": "string", "enum": values]
        case .array(let items): return ["type": "array", "items": inlineJSONSchema(items)]
        case .object(let properties):
            return objectSchema(properties)
        case .definition(let name, _), .reference(let name):
            return ["$ref": "#/$defs/\(name)"]
        }
    }

    private static func objectSchema(_ properties: [ArgumentProperty]) -> [String: Any] {
        var byName: [String: Any] = [:]
        for property in properties {
            var propertySchema = inlineJSONSchema(property.schema)
            if let description = property.description { propertySchema["description"] = description }
            byName[property.name] = propertySchema
        }
        var result: [String: Any] = ["type": "object", "properties": byName, "additionalProperties": false]
        let required = properties.filter(\.isRequired).map(\.name)
        if !required.isEmpty { result["required"] = required }
        return result
    }
}

// MARK: - OpenRouter answer formats

private struct ChatAnswer: Decodable {
    let choices: [ChatChoice]
}

private struct ChatChoice: Decodable {
    let message: ChatMessage
}

private struct ChatMessage: Decodable {
    let toolCalls: [ChatToolCall]?

    enum CodingKeys: String, CodingKey {
        case toolCalls = "tool_calls"
    }
}

private struct ChatToolCall: Decodable {
    let function: ChatFunction
}

private struct ChatFunction: Decodable {
    let name: String
    let arguments: String
}

private struct ErrorAnswer: Decodable {
    let error: ErrorDetail
}

private struct ErrorDetail: Decodable {
    let message: String?
}
