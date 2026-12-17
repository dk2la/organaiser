import Foundation

/// Lists the LLM models the user can pick for Capture.
public protocol LLMModelCatalog: Sendable {
    func models() async throws -> [LLMModel]
}

/// OpenRouter's public model list (`GET /api/v1/models`, no API key needed).
public struct OpenRouterModelCatalog: LLMModelCatalog {
    public static let modelsURL = URL(string: "https://openrouter.ai/api/v1/models")!

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func models() async throws -> [LLMModel] {
        let (data, response) = try await session.data(from: Self.modelsURL)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        return try Self.decodeModels(from: data)
    }

    /// Decodes the `/api/v1/models` response body.
    public static func decodeModels(from data: Data) throws -> [LLMModel] {
        try JSONDecoder().decode(Response.self, from: data).data.map { entry in
            let zeroPriced = entry.pricing.map { isZero($0.prompt) && isZero($0.completion) } ?? false
            return LLMModel(
                id: entry.id,
                name: entry.name ?? entry.id,
                isFree: zeroPriced || LLMModel.looksFree(id: entry.id)
            )
        }
    }

    private static func isZero(_ price: String?) -> Bool {
        price.flatMap { Double($0) } == 0
    }

    private struct Response: Decodable {
        let data: [Entry]
    }

    private struct Entry: Decodable {
        let id: String
        let name: String?
        let pricing: Pricing?
    }

    private struct Pricing: Decodable {
        let prompt: String?
        let completion: String?
    }
}
