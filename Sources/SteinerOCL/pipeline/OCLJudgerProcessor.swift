//
//  OCLJudgerProcessor.swift
//  ThesisCLI
//
//  Reads a CSV of (Domain, Spec, Steiner_OCL, GroundTruth, LLM As Judge, Explain),
//  calls the LLM for each unprocessed row, parses the <Judge> and <Explain> tags,
//  and writes both back to the CSV.
//  Resume-safe: rows that already have a judgment are skipped.
//

import Foundation
import Rainbow

public class OCLJudgerProcessor {

    private let generator = OCLJudgerGenerator()

    public init() {}

    // MARK: - Internal model

    private struct OCLJudgerRow {
        let domain: String
        let spec: String
        let steinerOCL: String
        let groundTruth: String
        var llmAsJudge: String?
        var explain: String?
    }

    // MARK: - Public API

    public func run(
        csvPath: String,
        datasetDirectory: String,
        provider: LLMProvider
    ) async {
        print("CSV path: \(csvPath)".applyingAll(color: .named(.cyan), styles: []))

        var rows: [OCLJudgerRow]
        do {
            rows = try loadCSV(from: csvPath)
        } catch {
            print("Failed to load CSV: \(error.localizedDescription)"
                .applyingAll(color: .named(.red), styles: [.bold]))
            return
        }

        let total = rows.count
        print("=== OCL LLM-As-Judge Pipeline === (\(total) rows)"
            .applyingAll(color: .named(.green), styles: [.bold]))

        for i in rows.indices {
            let row = rows[i]

            // Skip already-judged rows
            if let existing = row.llmAsJudge, !existing.isEmpty {
                print("  [\(i+1)/\(total)] SKIP (already judged): \(row.spec.prefix(60))..."
                    .applyingAll(color: .named(.lightYellow), styles: []))
                continue
            }

            // Skip rows with no ground truth
            if row.groundTruth.trimmingCharacters(in: .whitespacesAndNewlines) == "NA" {
                print("  [\(i+1)/\(total)] SKIP (no ground truth): \(row.spec.prefix(60))..."
                    .applyingAll(color: .named(.lightYellow), styles: []))
                continue
            }

            // Load PUML
            let pumlContent: String
            do {
                pumlContent = try loadPuml(domain: row.domain, datasetDirectory: datasetDirectory)
            } catch {
                print("  [\(i+1)/\(total)] ERROR loading PUML for '\(row.domain)': \(error.localizedDescription)"
                    .applyingAll(color: .named(.red), styles: [.bold]))
                continue
            }

            // Generate prompt and call LLM
            let prompt = generator.generatePrompt(
                pumlContent: pumlContent,
                spec: row.spec,
                oclConstraint: row.steinerOCL,
                groundTruth: row.groundTruth,
                explain: row.explain ?? ""
            )

            print("  [\(i+1)/\(total)] Judging: \(row.spec.prefix(60))..."
                .applyingAll(color: .named(.lightBlue), styles: []))

            do {
                let llm = LLMClient(provider: provider)
                let result = try await llm.request(prompt: prompt)
                let judgment = parseJudge(from: result.content)
                let explanation = parseExplain(from: result.content)
                rows[i].llmAsJudge = judgment
                rows[i].explain = explanation
                print("    -> \(judgment)"
                    .applyingAll(color: judgment == "true" ? .named(.green) : .named(.red), styles: [.bold]))
                print("    Explain: \(explanation.prefix(80))"
                    .applyingAll(color: .named(.white), styles: []))
            } catch {
                print("    LLM error: \(error.localizedDescription)"
                    .applyingAll(color: .named(.red), styles: [.bold]))
                continue
            }

            // Save CSV after each row (resume-safe)
            do {
                try saveCSV(rows: rows, to: csvPath)
            } catch {
                print("    Failed to save CSV: \(error.localizedDescription)"
                    .applyingAll(color: .named(.red), styles: [.bold]))
            }
        }

        print("=== OCL LLM-As-Judge Pipeline Complete ==="
            .applyingAll(color: .named(.green), styles: [.bold]))
    }

    // MARK: - CSV Parsing (RFC 4180)

    private func loadCSV(from path: String) throws -> [OCLJudgerRow] {
        let content = try String(contentsOfFile: path, encoding: .utf8)
        let records = parseCSV(content)

        guard let header = records.first else {
            throw NSError(domain: "OCLJudger", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Empty CSV"])
        }

        print("DEBUG records count: \(records.count)")
        print("DEBUG header (\(header.count) cols): \(header.map { "\"\($0.prefix(30).replacingOccurrences(of: "\n", with: "\\n").replacingOccurrences(of: "\r", with: "\\r"))\"" }.joined(separator: ", "))")

        guard let domainIdx = header.firstIndex(of: "Domain"),
              let specIdx   = header.firstIndex(of: "Spec"),
              let oclIdx    = header.firstIndex(of: "Steiner_OCL"),
              let gtIdx     = header.firstIndex(of: "GroundTruth") else {
            throw NSError(domain: "OCLJudger", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "Missing required columns (Domain, Spec, Steiner_OCL, GroundTruth)"])
        }

        let judgeIdx   = header.firstIndex(of: "LLM As Judge")
        let explainIdx = header.firstIndex(of: "Explain")

        var rows: [OCLJudgerRow] = []
        for record in records.dropFirst() {
            let maxRequired = max(domainIdx, specIdx, oclIdx, gtIdx)
            guard record.count > maxRequired else { continue }

            let domain  = record[domainIdx]
            let spec    = record[specIdx]
            let ocl     = record[oclIdx]
            let gt      = record[gtIdx]
            let judge: String?
            if let ji = judgeIdx, ji < record.count, !record[ji].isEmpty {
                judge = record[ji]
            } else {
                judge = nil
            }
            let explain: String?
            if let ei = explainIdx, ei < record.count, !record[ei].isEmpty {
                explain = record[ei]
            } else {
                explain = nil
            }

            rows.append(OCLJudgerRow(
                domain: domain,
                spec: spec,
                steinerOCL: ocl,
                groundTruth: gt,
                llmAsJudge: judge,
                explain: explain
            ))
        }
        return rows
    }

    /// Minimal RFC 4180 CSV parser that handles quoted fields with embedded newlines and escaped quotes.
    private func parseCSV(_ input: String) -> [[String]] {
        // Swift treats \r\n as a single grapheme cluster Character; normalize to \n first.
        let input = input.replacingOccurrences(of: "\r\n", with: "\n")
        var records: [[String]] = []
        var fields: [String] = []
        var field = ""
        var inQuotes = false
        var i = input.startIndex

        while i < input.endIndex {
            let c = input[i]

            if inQuotes {
                if c == "\"" {
                    let next = input.index(after: i)
                    if next < input.endIndex && input[next] == "\"" {
                        // Escaped double-quote: "" → "
                        field.append("\"")
                        i = input.index(after: next)
                        continue
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(c)
                }
            } else {
                if c == "\"" {
                    inQuotes = true
                } else if c == "," {
                    fields.append(field)
                    field = ""
                } else if c == "\n" {
                    fields.append(field)
                    field = ""
                    records.append(fields)
                    fields = []
                } else {
                    field.append(c)
                }
            }

            i = input.index(after: i)
        }

        // Flush any trailing field/record
        if !field.isEmpty || !fields.isEmpty {
            fields.append(field)
            records.append(fields)
        }

        return records
    }

    // MARK: - CSV Writing

    private func saveCSV(rows: [OCLJudgerRow], to path: String) throws {
        var lines: [String] = []
        lines.append(csvRow(["Domain", "Spec", "Steiner_OCL", "GroundTruth", "LLM As Judge", "Explain"]))
        for row in rows {
            lines.append(csvRow([
                row.domain,
                row.spec,
                row.steinerOCL,
                row.groundTruth,
                row.llmAsJudge ?? "",
                row.explain ?? ""
            ]))
        }
        let content = lines.joined(separator: "\n")
        try content.write(toFile: path, atomically: true, encoding: .utf8)
    }

    private func csvRow(_ fields: [String]) -> String {
        fields.map { field in
            let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\""
        }.joined(separator: ",")
    }

    // MARK: - Response Parsing

    /// Extracts the judgment from `<Judge>...</Judge>` tag.
    /// Normalizes to "true" or "false"; falls back to scanning for bare true/false.
    private func parseJudge(from response: String) -> String {
        let lowered = response.lowercased()

        if let start = lowered.range(of: "<judge>") {
            let afterTag = lowered[start.upperBound...]
            if let end = afterTag.range(of: "</judge>") {
                let value = afterTag[..<end.lowerBound]
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if value.contains("true") { return "true" }
                if value.contains("false") { return "false" }
            }
        }

        // Fallback: scan for bare true/false
        if lowered.contains("true") { return "true" }
        if lowered.contains("false") { return "false" }
        return "unknown"
    }

    /// Extracts the explanation from `<Explain>...</Explain>` tag.
    private func parseExplain(from response: String) -> String {
        let lowered = response.lowercased()
        if let start = lowered.range(of: "<explain>") {
            let afterTag = response[start.upperBound...]
            if let end = afterTag.range(of: "</explain>", options: .caseInsensitive) {
                return afterTag[..<end.lowerBound]
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return ""
    }

    // MARK: - PUML Loading

    private func loadPuml(domain: String, datasetDirectory: String) throws -> String {
        let pumlPath = (datasetDirectory as NSString).appendingPathComponent("\(domain).puml")
        return try String(contentsOfFile: pumlPath, encoding: .utf8)
    }
}
