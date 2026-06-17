import Foundation

/// LLM provider implementation for the Anthropic Messages API.
/// Supports extended thinking, output effort config, and temperature.
public struct AnthropicProvider: LLMProvider {
    private let apiKey: String
    private let model: String
    private let apiVersion: String
    private let maxTokens: Int
    private let temperature: Double?
    private let thinkingBudget: Int?
    private let effort: String?
    private let endpointURL = URL(string: "https://api.anthropic.com/v1/messages")!

    private static let retriableStatusCodes = [429, 503, 529]

    /// - Parameters:
    ///   - apiKey: Anthropic API key (defaults to global `ANTHROPIC_API_KEY`).
    ///   - model: Model identifier (defaults to global `ANTHROPIC_MODEL`).
    ///   - apiVersion: API version header value.
    ///   - maxTokens: Maximum output tokens.
    ///   - temperature: Sampling temperature (omitted from request when `nil`).
    ///   - thinkingBudget: When set, enables extended thinking with this token budget.
    ///   - effort: Output effort level (`"high"`, `"medium"`, `"low"`). Omitted when `nil`.
    public init(
        apiKey: String = ANTHROPIC_API_KEY,
        model: String = ANTHROPIC_MODEL,
        apiVersion: String = "2023-06-01",
        maxTokens: Int = 128000,
        temperature: Double? = 1,
        thinkingBudget: Int? = 100000,
        effort: String? = "high"
    ) {
        self.apiKey = apiKey
        self.model = model
        self.apiVersion = apiVersion
        self.maxTokens = maxTokens
        self.temperature = temperature
        self.thinkingBudget = thinkingBudget
        self.effort = effort
    }

    public func performRequest(prompt: Prompt) async throws -> LLMResponse {
        guard !apiKey.isEmpty else { throw LLMError.missingAPIKey }
        guard !model.isEmpty else { throw LLMError.missingModel }

        let userContent: [AnthropicContentBlock] = [
            AnthropicContentBlock(type: "text", text: prompt.user)
        ]
        let message = AnthropicMessage(role: "user", content: userContent)

        var thinking: AnthropicThinking?
        if let budget = thinkingBudget {
            thinking = AnthropicThinking(type: "enabled", budget_tokens: budget)
        }

        var outputConfig: AnthropicOutputConfig?
        if let effort {
            outputConfig = AnthropicOutputConfig(effort: effort)
        }

        let body = AnthropicRequest(
            model: model,
            max_tokens: maxTokens,
            temperature: temperature,
            system: prompt.system,
            messages: [message],
            thinking: thinking,
            output_config: outputConfig
        )

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 300
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")

        let encoder = JSONEncoder()
        request.httpBody = try encoder.encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw LLMError.invalidResponse
        }

        if (200...299).contains(httpResponse.statusCode) {
            let decoded = try JSONDecoder().decode(AnthropicResponse.self, from: data)
            guard let text = decoded.content.first(where: { $0.type == "text" })?.text,
                  !text.isEmpty else {
                throw LLMError.emptyContent
            }
            return LLMResponse(
                content: text,
                usage: LLMUsage(
                    promptTokens: decoded.usage.input_tokens,
                    completionTokens: decoded.usage.output_tokens,
                    totalTokens: decoded.usage.input_tokens + decoded.usage.output_tokens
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

// MARK: - Anthropic-specific Codable DTOs

struct AnthropicContentBlock: Codable {
    let type: String
    let text: String?
}

struct AnthropicMessage: Codable {
    let role: String
    let content: [AnthropicContentBlock]
}

struct AnthropicThinking: Codable {
    let type: String
    let budget_tokens: Int
}

struct AnthropicOutputConfig: Codable {
    let effort: String
}

struct AnthropicRequest: Encodable {
    let model: String
    let max_tokens: Int
    let temperature: Double?
    let system: String
    let messages: [AnthropicMessage]
    let thinking: AnthropicThinking?
    let output_config: AnthropicOutputConfig?

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(model, forKey: .model)
        try container.encode(max_tokens, forKey: .max_tokens)
        try container.encode(system, forKey: .system)
        try container.encode(messages, forKey: .messages)
        try container.encodeIfPresent(temperature, forKey: .temperature)
        try container.encodeIfPresent(thinking, forKey: .thinking)
        try container.encodeIfPresent(output_config, forKey: .output_config)
    }

    enum CodingKeys: String, CodingKey {
        case model, max_tokens, temperature, system, messages, thinking, output_config
    }
}

struct AnthropicUsage: Codable {
    let input_tokens: Int
    let output_tokens: Int
}

struct AnthropicResponse: Codable {
    let content: [AnthropicContentBlock]
    let usage: AnthropicUsage
}
