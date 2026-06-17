import Foundation

/// Facade that wraps any `LLMProvider` and adds automatic retry with exponential backoff.
public struct LLMClient {
    private let provider: LLMProvider
    private let maxRetries: Int
    private let initialBackoffSeconds: Double

    private static let maxBackoffSeconds: Double = 60
    private static let retriableStatusCodes = [429, 503]

    public init(
        provider: LLMProvider,
        maxRetries: Int = 5,
        initialBackoffSeconds: Double = 2
    ) {
        self.provider = provider
        self.maxRetries = maxRetries
        self.initialBackoffSeconds = initialBackoffSeconds
    }

    /// Send a prompt to the underlying provider, retrying on 429/503 with exponential backoff.
    public func request(prompt: Prompt) async throws -> LLMResponse {
        var lastRetriable: RetriableHTTPError?
        for attempt in 0...maxRetries {
            do {
                return try await provider.performRequest(prompt: prompt)
            } catch let error as RetriableHTTPError where attempt < maxRetries {
                lastRetriable = error
                let delaySeconds: Double
                if let retryAfter = error.retryAfterSeconds, retryAfter > 0 {
                    delaySeconds = Double(min(retryAfter, Int(Self.maxBackoffSeconds)))
                } else {
                    let backoff = initialBackoffSeconds * pow(2.0, Double(attempt))
                    delaySeconds = min(backoff, Self.maxBackoffSeconds)
                }
                try await Task.sleep(nanoseconds: UInt64(delaySeconds * 1_000_000_000))
            } catch {
                throw error
            }
        }
        if let last = lastRetriable {
            throw LLMError.httpError(statusCode: last.statusCode, body: last.body)
        }
        fatalError("Unreachable")
    }
}
