import Foundation

/// Contract that every LLM backend must satisfy.
/// Implementations handle endpoint, authentication, and response-format differences.
public protocol LLMProvider {
    func performRequest(prompt: Prompt) async throws -> LLMResponse
}

/// Unified response returned by any `LLMProvider`.
public struct LLMResponse {
    public let content: String
    public let usage: LLMUsage
}

/// Provider-agnostic token-usage counters.
public struct LLMUsage {
    public let promptTokens: Int
    public let completionTokens: Int
    public let totalTokens: Int
}

/// Errors that can occur while requesting a completion from any LLM provider.
public enum LLMError: Error, LocalizedError {
    case missingAPIKey
    case missingModel
    case invalidResponse
    case httpError(statusCode: Int, body: String?)
    case emptyContent

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "API key is empty. Please configure your API key."
        case .missingModel:
            return "Model identifier is empty. Please configure your model."
        case .invalidResponse:
            return "The server returned an invalid response."
        case let .httpError(statusCode, body):
            if let body {
                return "HTTP error \(statusCode): \(body)"
            }
            return "HTTP error \(statusCode) with no response body."
        case .emptyContent:
            return "The completion response did not contain any content."
        }
    }
}

/// Retriable HTTP error (429 rate limit, 503 unavailable). Used by `LLMClient` for retry logic.
struct RetriableHTTPError: Error {
    let statusCode: Int
    let body: String?
    let retryAfterSeconds: Int?
}
