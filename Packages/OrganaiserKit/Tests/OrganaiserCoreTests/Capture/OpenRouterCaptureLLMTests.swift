import Foundation
import OrganaiserCore
import Testing

/// The OpenRouter adapter's request and answer formats; no network.
struct OpenRouterCaptureLLMTests {
    private let request = ProposalRequest(
        modelID: "anthropic/claude-haiku-5.5",
        instructions: "Make Tasks.",
        transcript: "Buy milk",
        tools: [LLMTool(
            name: "create_task",
            description: "Create a Task.",
            parameters: .object([
                ArgumentProperty(name: "title", schema: .string(), isRequired: true, description: "The title."),
                ArgumentProperty(name: "projectKey", schema: .oneOf(["ORG"]), isRequired: false, description: nil)
            ]))]
    )

    @Test func theRequestIsOneChatCompletionWithTheToolsAndTheKey() throws {
        let urlRequest = try OpenRouterCaptureLLM.urlRequest(for: request, apiKey: "sk-or-test")

        #expect(urlRequest.url?.absoluteString == "https://openrouter.ai/api/v1/chat/completions")
        #expect(urlRequest.httpMethod == "POST")
        #expect(urlRequest.value(forHTTPHeaderField: "Authorization") == "Bearer sk-or-test")
        #expect(urlRequest.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let data = try #require(urlRequest.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
        let expected: NSDictionary = [
            "model": "anthropic/claude-haiku-5.5",
            "messages": [
                ["role": "system", "content": "Make Tasks."],
                ["role": "user", "content": "Buy milk"]
            ],
            "tools": [[
                "type": "function",
                "function": [
                    "name": "create_task",
                    "description": "Create a Task.",
                    "parameters": [
                        "type": "object",
                        "additionalProperties": false,
                        "properties": [
                            "title": ["type": "string", "description": "The title."],
                            "projectKey": ["type": "string", "enum": ["ORG"]]
                        ],
                        "required": ["title"]
                    ]
                ]
            ]],
            "tool_choice": "auto",
            "parallel_tool_calls": true,
            "max_tokens": 2000,
            "provider": ["data_collection": "deny"]
        ]
        #expect(body == expected)
    }

    @Test func aLongAnswerGetsMoreRoomAndTime() throws {
        var long = request
        long.maxTokens = 9_000
        let urlRequest = try OpenRouterCaptureLLM.urlRequest(for: long, apiKey: "sk-or-test")
        let body = try JSONSerialization.jsonObject(with: try #require(urlRequest.httpBody)) as? [String: Any]
        #expect(body?["max_tokens"] as? Int == 9_000)
        #expect(urlRequest.timeoutInterval == 300)
    }

    @Test func theToolCallsAreReadFromTheAnswer() throws {
        let answer = Data(#"""
        {"choices": [{"finish_reason": "tool_calls", "message": {"role": "assistant", "content": null,
          "tool_calls": [
            {"id": "a", "type": "function",
             "function": {"name": "create_task", "arguments": "{\"title\":\"Buy milk\"}"}},
            {"id": "b", "type": "function",
             "function": {"name": "create_task", "arguments": "{\"title\":\"Call mum\"}"}}
          ]}}]}
        """#.utf8)

        #expect(try OpenRouterCaptureLLM.toolCalls(from: answer) == [
            LLMToolCall(name: "create_task", arguments: #"{"title":"Buy milk"}"#),
            LLMToolCall(name: "create_task", arguments: #"{"title":"Call mum"}"#)
        ])
    }

    @Test func anAnswerWithoutToolCallsHasNone() throws {
        let answer = Data(#"{"choices": [{"message": {"role": "assistant", "content": "Nothing to do."}}]}"#.utf8)

        #expect(try OpenRouterCaptureLLM.toolCalls(from: answer).isEmpty)
    }

    @Test func anHTTPErrorCarriesOpenRoutersMessage() {
        let body = Data(#"{"error": {"code": 400, "message": "Model not found"}}"#.utf8)

        let error = OpenRouterCaptureLLM.error(status: 400, body: body)

        #expect(error == .http(status: 400, message: "Model not found"))
        #expect(error.localizedDescription == "OpenRouter reported an error (400): Model not found")
    }

    @Test func withoutAKeyThereIsNoCall() async {
        let llm = OpenRouterCaptureLLM(secrets: InMemorySecretStore())

        await #expect(throws: CaptureLLMError.missingAPIKey) {
            try await llm.propose(request)
        }
    }
}
