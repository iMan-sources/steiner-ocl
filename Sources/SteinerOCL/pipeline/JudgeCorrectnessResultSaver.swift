//
//  JudgeCorrectnessResultSaver.swift
//  ThesisCLI
//
//  Saves judge-correctness results to JSON: {domain}_judge.json in output directory.
//

import Foundation

// MARK: - Payload

public struct JudgeResult: Codable {
    public let domain: String
    public let payload: [JudgeSpecification]
}

public struct JudgeSpecification: Codable {
    public let spec: String
    public let result: JudgeResultPayload
}

public struct JudgeResultPayload: Codable {
    public let spec: String
    public let oclConstraint: String
    public let correctness: Bool
    public let explanation: String?
    public let rawResponse: String
    public let promptTokens: Int
    public let completionTokens: Int
    public let totalTokens: Int

    // MARK: - CPM (cost per 1M tokens)
    private static let inputCPM = 30.0
    private static let outputCPM = 60.0

    public var inputCost: Double {
        (Double(promptTokens) / 1_000_000) * Self.inputCPM
    }
    public var outputCost: Double {
        (Double(completionTokens) / 1_000_000) * Self.outputCPM
    }
    public var totalPrice: Double {
        inputCost + outputCost
    }

    enum CodingKeys: String, CodingKey {
        case spec, oclConstraint, correctness, explanation, rawResponse
        case promptTokens = "prompt_tokens"
        case completionTokens = "completion_tokens"
        case totalTokens = "total_tokens"
        case inputCost = "input_cost"
        case outputCost = "output_cost"
        case totalPrice = "total_price"
    }

    public init(spec: String, oclConstraint: String, correctness: Bool, explanation: String?, rawResponse: String, promptTokens: Int, completionTokens: Int, totalTokens: Int) {
        self.spec = spec
        self.oclConstraint = oclConstraint
        self.correctness = correctness
        self.explanation = explanation
        self.rawResponse = rawResponse
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.totalTokens = totalTokens
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        spec = try container.decode(String.self, forKey: .spec)
        oclConstraint = try container.decode(String.self, forKey: .oclConstraint)
        correctness = try container.decode(Bool.self, forKey: .correctness)
        explanation = try container.decodeIfPresent(String.self, forKey: .explanation)
        rawResponse = try container.decode(String.self, forKey: .rawResponse)
        promptTokens = try container.decode(Int.self, forKey: .promptTokens)
        completionTokens = try container.decode(Int.self, forKey: .completionTokens)
        totalTokens = try container.decode(Int.self, forKey: .totalTokens)
        _ = try container.decodeIfPresent(Double.self, forKey: .inputCost)
        _ = try container.decodeIfPresent(Double.self, forKey: .outputCost)
        _ = try container.decodeIfPresent(Double.self, forKey: .totalPrice)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(spec, forKey: .spec)
        try container.encode(oclConstraint, forKey: .oclConstraint)
        try container.encode(correctness, forKey: .correctness)
        try container.encodeIfPresent(explanation, forKey: .explanation)
        try container.encode(rawResponse, forKey: .rawResponse)
        try container.encode(promptTokens, forKey: .promptTokens)
        try container.encode(completionTokens, forKey: .completionTokens)
        try container.encode(totalTokens, forKey: .totalTokens)
        try container.encode(inputCost, forKey: .inputCost)
        try container.encode(outputCost, forKey: .outputCost)
        try container.encode(totalPrice, forKey: .totalPrice)
    }
}

// MARK: - Saver

public enum JudgeCorrectnessResultSaver {

    public static func sanitizeDomain(_ domain: String) -> String {
        let unsafe = CharacterSet(charactersIn: "&/\\")
        return domain.unicodeScalars.map { unsafe.contains($0) ? "_" : String($0) }.joined()
    }

    public static func save(domain: String, specifications: [JudgeSpecification], outputDirectory: String) throws {
        let sanitized = sanitizeDomain(domain)
        let filename = "\(sanitized)_judge.json"
        let outputURL = URL(fileURLWithPath: outputDirectory).appendingPathComponent(filename)

        let fileManager = FileManager.default
        let dirURL = outputURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: dirURL.path) {
            try fileManager.createDirectory(at: dirURL, withIntermediateDirectories: true, attributes: nil)
        }

        let result = JudgeResult(domain: domain, payload: specifications)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        let data = try encoder.encode(result)
        try data.write(to: outputURL)
    }

    public static func appendOrCreate(domain: String, specifications: [JudgeSpecification], outputDirectory: String) throws {
        let sanitized = sanitizeDomain(domain)
        let filename = "\(sanitized)_judge.json"
        let outputURL = URL(fileURLWithPath: outputDirectory).appendingPathComponent(filename)

        var existing: [JudgeSpecification] = []
        if FileManager.default.fileExists(atPath: outputURL.path) {
            let data = try Data(contentsOf: outputURL)
            let decoded = try JSONDecoder().decode(JudgeResult.self, from: data)
            existing = decoded.payload
        }

        let merged = existing + specifications
        try save(domain: domain, specifications: merged, outputDirectory: outputDirectory)
    }

    public static func loadExistingSpecs(domain: String, outputDirectory: String) -> Set<String> {
        let sanitized = sanitizeDomain(domain)
        let filename = "\(sanitized)_judge.json"
        let outputURL = URL(fileURLWithPath: outputDirectory).appendingPathComponent(filename)

        guard FileManager.default.fileExists(atPath: outputURL.path),
              let data = try? Data(contentsOf: outputURL),
              let decoded = try? JSONDecoder().decode(JudgeResult.self, from: data)
        else { return [] }

        return Set(decoded.payload.map { $0.spec })
    }
}
