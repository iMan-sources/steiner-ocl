import Foundation

/// LLM provider implementation for the OpenAI Chat Completions API.
public struct OpenAIProvider: LLMProvider {
    private let apiKey: String
    private let model: String
    private let endpointURL = URL(string: "https://api.openai.com/v1/chat/completions")!

    private static let retriableStatusCodes = [429, 503]

    public init(
        apiKey: String = OPENAI_API_KEY,
        model: String = OPENAI_MODEL
    ) {
        self.apiKey = apiKey
        self.model = model
    }

    public func performRequest(prompt: Prompt) async throws -> LLMResponse {
        guard !apiKey.isEmpty else { throw LLMError.missingAPIKey }
        guard !model.isEmpty else { throw LLMError.missingModel }

        let body = OpenAIChatRequest(
            model: model,
            messages: [
                OpenAIChatMessage(role: "system", content: prompt.system),
                OpenAIChatMessage(role: "user", content: prompt.user)
            ],
            temperature: 0
        )

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw LLMError.invalidResponse
        }

        if (200...299).contains(httpResponse.statusCode) {
            let decoded = try JSONDecoder().decode(OpenAIChatResponse.self, from: data)
            guard let content = decoded.choices.first?.message.content, !content.isEmpty else {
                throw LLMError.emptyContent
            }
            return LLMResponse(
                content: content,
                usage: LLMUsage(
                    promptTokens: decoded.usage.prompt_tokens,
                    completionTokens: decoded.usage.completion_tokens,
                    totalTokens: decoded.usage.total_tokens
                )
            )
        }

        let responseBody = String(data: data, encoding: .utf8)
        if Self.retriableStatusCodes.contains(httpResponse.statusCode) {
            throw RetriableHTTPError(
                statusCode: httpResponse.statusCode,
                body: responseBody,
                retryAfterSeconds: parseRetryAfter(from: httpResponse)
            )
        }
        throw LLMError.httpError(statusCode: httpResponse.statusCode, body: responseBody)
    }

    private func parseRetryAfter(from response: HTTPURLResponse) -> Int? {
        guard let value = response.value(forHTTPHeaderField: "Retry-After") else { return nil }
        return Int(value)
    }
}

// MARK: - OpenAI-specific Codable DTOs

struct OpenAIChatMessage: Codable {
    let role: String
    let content: String
}

struct OpenAIChatRequest: Codable {
    let model: String
    let messages: [OpenAIChatMessage]
    let temperature: Double
}

struct OpenAIChatUsage: Codable {
    let prompt_tokens: Int
    let completion_tokens: Int
    let total_tokens: Int
}

struct OpenAIChatResponse: Codable {
    let choices: [Choice]
    let usage: OpenAIChatUsage

    struct Choice: Codable {
        let message: OpenAIChatMessage
    }
}
