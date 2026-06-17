//
//  Lemmatizer.swift
//  ThesisCLI
//
//  Created by Le Anh on 30/1/26.
//

import Foundation

/// Request body for the lemmatize endpoint: `{"origin": ["phrase1", "phrase2", ...]}`.
private struct LemmatizeRequest: Encodable {
    let origin: [String]
}

/// Errors that can occur while calling the lemmatize service.
public enum LemmatizerError: Error, LocalizedError {
    case invalidResponse
    case httpError(statusCode: Int, body: String?)
    case decodingError(underlying: Error)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return "The server returned an invalid response."
        case let .httpError(statusCode, body):
            if let body {
                return "HTTP error \(statusCode): \(body)"
            } else {
                return "HTTP error \(statusCode) with no response body."
            }
        case let .decodingError(underlying):
            return "Failed to decode lemmatize response: \(underlying.localizedDescription)"
        }
    }
}

/// Client for the local lemmatize service. POSTs a string array and returns a mapping of each phrase to its lemmatized words.
public class Lemmatizer {
    private let baseURL: URL

    /// Creates a lemmatizer with the given base URL (default: `http://localhost:6868`).
    public init(baseURL: URL = URL(string: "http://localhost:6868")!) {
        self.baseURL = baseURL
    }

    /// Lemmatizes the given phrases by calling the service. Returns a dictionary mapping each input phrase to an array of lemmatized words.
    /// - Parameter phrases: Array of strings to lemmatize (e.g. `["running fast", "better results"]`).
    /// - Returns: Mapping from each phrase to its lemmatized tokens (e.g. `["running fast": ["run", "fast"], "better results": ["well", "result"]]`).
    public func lemmatize(phrases: [String]) async throws -> [String: [String]] {
        let endpointURL = baseURL.appending(path: "lemmatize")

        let body = LemmatizeRequest(origin: phrases)
        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw LemmatizerError.invalidResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let responseBody = String(data: data, encoding: .utf8)
            throw LemmatizerError.httpError(statusCode: httpResponse.statusCode, body: responseBody)
        }

        do {
            return try JSONDecoder().decode([String: [String]].self, from: data)
        } catch {
            throw LemmatizerError.decodingError(underlying: error)
        }
    }
}

// MARK: - Graph node name lemmatization

/// Lemmatizes the `name` attribute of every node in the graph in place.
/// Uses `node.attributes["name"] ?? node.id` as the phrase to lemmatize; updates only `attributes["name"]`.
/// Requires the lemmatizer HTTP service to be running (e.g. on http://localhost:6868).
public func lemmatizeNodeNames(graph: MultiDiGraph, lemmatizer: Lemmatizer) async throws {
    let nodes = graph.allNodes()
    guard !nodes.isEmpty else { return }

    let nodeIdToPhrase: [(id: String, phrase: String)] = nodes.map { node in
        let phrase = node.attributes["name"] as? String ?? node.id
        return (node.id, phrase)
    }
    let uniquePhrases = Array(Set(nodeIdToPhrase.map(\.phrase)))
    let mapping = try await lemmatizer.lemmatize(phrases: uniquePhrases)

    for (nodeId, phrase) in nodeIdToPhrase {
        let words = mapping[phrase] ?? []
        let lemmatizedName = words.isEmpty ? phrase : words.joined(separator: " ")
        graph.setNodeAttribute(id: nodeId, key: "name", value: lemmatizedName)
    }
}
