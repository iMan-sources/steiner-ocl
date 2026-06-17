import Foundation

// MARK: - Global configuration

/// Global configuration for OpenAI access.
public var OPENAI_API_KEY: String = ""
public var OPENAI_MODEL: String = "gpt-4o"

/// Global configuration for Anthropic access.
public var ANTHROPIC_API_KEY: String = ""
public var ANTHROPIC_MODEL: String = "claude-opus-4-6"

// MARK: - Backward-compatible wrapper

/// Thin backward-compatible wrapper so existing call sites that use `LLMRequester()`
/// continue to compile. Prefer using `LLMClient(provider:)` directly for new code.
@available(*, deprecated, message: "Use LLMClient(provider:) instead")
public struct LLMRequester {
    private let client: LLMClient

    public init(
        apiKey: String = OPENAI_API_KEY,
        model: String = OPENAI_MODEL,
        maxRetries: Int = 5,
        initialBackoffSeconds: Double = 2
    ) {
        let provider = OpenAIProvider(apiKey: apiKey, model: model)
        self.client = LLMClient(provider: provider,
                                maxRetries: maxRetries,
                                initialBackoffSeconds: initialBackoffSeconds)
    }

    public func request(prompt: Prompt) async throws -> LLMResponse {
        try await client.request(prompt: prompt)
    }
}
