//
//  SteinerResultSaver.swift
//  ThesisCLI
//
//  Saves Steiner pipeline result to JSON: {domain}_steiner.json in output directory.
//

import Foundation

// MARK: - Payload

/// Payload written to `{domain}_steiner.json` when each Automator request completes.
public struct SteinerResult : Codable {
    public let domain: String
    public let payload: [SteinerSpecification]
}

public struct SteinerSpecification : Codable {
    let spec: String
    let result: SteinerResultPayload
}

public struct SteinerResultPayload: Codable {
    public let spec: String
    public let kNodes: [String]
    public let steinerFoundTime: Double
    public let steinerNodes: [String]
    public let prompt: String
    public let oclConstraint: String
    /// Prompt tokens from the LLM request.
    public let promptTokens: Int
    /// Completion tokens from the LLM request.
    public let completionTokens: Int
    /// Total tokens from the LLM request.
    public let totalTokens: Int

    // MARK: - CPM (cost per 1M tokens)
    private static let inputCPM = 30.0
    private static let outputCPM = 60.0

    /// Input cost: (promptTokens / 1_000_000) * inputCPM.
    public var inputCost: Double {
        (Double(promptTokens) / 1_000_000) * Self.inputCPM
    }
    /// Output cost: (completionTokens / 1_000_000) * outputCPM.
    public var outputCost: Double {
        (Double(completionTokens) / 1_000_000) * Self.outputCPM
    }
    /// Total price: inputCost + outputCost.
    public var totalPrice: Double {
        inputCost + outputCost
    }

    enum CodingKeys: String, CodingKey {
        case spec, kNodes, steinerFoundTime, steinerNodes, prompt, oclConstraint
        case promptTokens = "prompt_tokens"
        case completionTokens = "completion_tokens"
        case totalTokens = "total_tokens"
        case inputCost = "input_cost"
        case outputCost = "output_cost"
        case totalPrice = "total_price"
    }

    public init(spec: String, kNodes: [String], steinerFoundTime: Double, steinerNodes: [String], prompt: String, oclConstraint: String, promptTokens: Int, completionTokens: Int, totalTokens: Int) {
        self.spec = spec
        self.kNodes = kNodes
        self.steinerFoundTime = steinerFoundTime
        self.steinerNodes = steinerNodes
        self.prompt = prompt
        self.oclConstraint = oclConstraint
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.totalTokens = totalTokens
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        spec = try container.decode(String.self, forKey: .spec)
        kNodes = try container.decode([String].self, forKey: .kNodes)
        steinerFoundTime = try container.decode(Double.self, forKey: .steinerFoundTime)
        steinerNodes = try container.decode([String].self, forKey: .steinerNodes)
        prompt = try container.decode(String.self, forKey: .prompt)
        oclConstraint = try container.decode(String.self, forKey: .oclConstraint)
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
        try container.encode(kNodes, forKey: .kNodes)
        try container.encode(steinerFoundTime, forKey: .steinerFoundTime)
        try container.encode(steinerNodes, forKey: .steinerNodes)
        try container.encode(prompt, forKey: .prompt)
        try container.encode(oclConstraint, forKey: .oclConstraint)
        try container.encode(promptTokens, forKey: .promptTokens)
        try container.encode(completionTokens, forKey: .completionTokens)
        try container.encode(totalTokens, forKey: .totalTokens)
        try container.encode(inputCost, forKey: .inputCost)
        try container.encode(outputCost, forKey: .outputCost)
        try container.encode(totalPrice, forKey: .totalPrice)
    }
}

// MARK: - JsonSaver

public enum SteinerResultSaver {
    /// Sanitizes a domain string for use in a filename (e.g. `Royal&Loyal` → `Royal_Loyal`).
    public static func sanitizeDomain(_ domain: String) -> String {
        let unsafe = CharacterSet(charactersIn: "&/\\")
        return domain.unicodeScalars.map { unsafe.contains($0) ? "_" : String($0) }.joined()
    }

    /// Derives domain from PUML file path (last path component without `.puml`, sanitized).
    public static func domainFromPumlPath(_ pumlPath: String) -> String {
        let name = (pumlPath as NSString).lastPathComponent
        let withoutExt = (name as NSString).deletingPathExtension
        return sanitizeDomain(withoutExt)
    }

    /// Writes payload to `outputDirectory/{domain}_steiner.json`. Creates `outputDirectory` if needed.
    public static func save(domain: String, spec: String, payload: SteinerResultPayload, outputDirectory: String) throws {
        try save(domain: domain, specifications: [SteinerSpecification(spec: spec, result: payload)], outputDirectory: outputDirectory)
    }

    /// Writes full payload (all specs + results) to `outputDirectory/{domain}_steiner.json`. Creates `outputDirectory` if needed.
    public static func save(domain: String, specifications: [SteinerSpecification], outputDirectory: String) throws {
        let sanitized = sanitizeDomain(domain)
        let filename = "\(sanitized)_steiner.json"
        let outputURL = URL(fileURLWithPath: outputDirectory).appendingPathComponent(filename)

        let fileManager = FileManager.default
        let dirURL = outputURL.deletingLastPathComponent()
        if !fileManager.fileExists(atPath: dirURL.path) {
            try fileManager.createDirectory(at: dirURL, withIntermediateDirectories: true, attributes: nil)
        }

        let result = SteinerResult(
            domain: domain,
            payload: specifications
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        let data = try encoder.encode(result)
        try data.write(to: outputURL)
    }
}
