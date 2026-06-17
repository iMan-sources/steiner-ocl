import Foundation
import Rainbow

// MARK: - Debug Step

enum SteinerDebugStep {
    case extractCandidates
    case candidateDistances
    case topKCandidates
    case steinerTreeFound
    case steinerPrompt
    case llmCall(provider: LLMProvider)
}

// MARK: - Steiner Debugger

struct SteinerDebugger {

    private let k: Int

    init(k: Int) {
        self.k = k
    }

    func run(_ step: SteinerDebugStep, domainName: String, spec: String) async throws {
        let pumlPath = datasetPUMLPath(domainName: domainName)
        guard FileManager.default.fileExists(atPath: pumlPath) else {
            print("PUML file not found: \(pumlPath)".applyingAll(color: .named(.red), styles: [.bold]))
            return
        }

        let graph = try PUMLToGraphConverter().convertFile(filepath: pumlPath)
        let graphExtractor = GraphExtractor()
        let mapping = graphExtractor.extractDesc(from: graph)

        switch step {
        case .extractCandidates:
            printExtractCandidates(domainName: domainName, spec: spec, mapping: mapping)

        case .candidateDistances:
            try await printCandidateDistances(domainName: domainName, spec: spec, mapping: mapping)

        case .topKCandidates:
            try await printTopKCandidates(domainName: domainName, spec: spec, mapping: mapping)

        case .steinerTreeFound:
            try await printSteinerTreeFound(domainName: domainName, spec: spec, graph: graph, mapping: mapping)

        case .steinerPrompt:
            try await printSteinerPrompt(
                domainName: domainName, spec: spec,
                graph: graph, graphExtractor: graphExtractor, mapping: mapping
            )

        case .llmCall(let provider):
            try await printLLMCall(
                domainName: domainName, spec: spec,
                graph: graph, graphExtractor: graphExtractor, mapping: mapping,
                provider: provider
            )
        }
    }

    // MARK: - Banner Helper

    private func printBanner(title: String, spec: String) {
        let rule = String(repeating: "=", count: title.count)
        print(rule.applyingAll(color: .named(.cyan), styles: [.bold]))
        print(title.applyingAll(color: .named(.cyan), styles: [.bold]))
        print(rule.applyingAll(color: .named(.cyan), styles: [.bold]))
        print("Spec : \(spec)".applyingAll(color: .named(.lightBlue), styles: [.bold]))
        print(rule.applyingAll(color: .named(.cyan), styles: [.bold]))
    }

    // MARK: - Embed Helper

    private func embedAndRank(
        spec: String, mapping: GraphExtractor.CandidateMapping
    ) async throws -> (embedder: Embedder, distances: [Float], ranked: [(nodeId: String, distance: Float)]) {
        let embedder = Embedder()
        let distances = try await embedder.loadAndEmbed((spec: spec, candidates: mapping.candidates))
        let ranked = embedder.findTopK(distances: distances, nodeIds: mapping.nodeIds, k: mapping.candidates.count)
        return (embedder, distances, ranked)
    }

    // MARK: - Steiner Tree Helper

    private func findSteiner(
        spec: String, graph: MultiDiGraph, mapping: GraphExtractor.CandidateMapping
    ) async throws -> (terminals: [String], result: SteinerTreeResult) {
        let (_, distances, _) = try await embedAndRank(spec: spec, mapping: mapping)
        let embedder = Embedder()
        let topK = embedder.findTopK(distances: distances, nodeIds: mapping.nodeIds, k: k)
        let terminals = topK.map { $0.nodeId }
        let undirectedGraph = graph.toUndirectedWeightedGraph()
        let finder = SteinerTreeFinder(graph: undirectedGraph)
        let steinerResult = finder.findSteinerTree(terminals: terminals)
        return (terminals, steinerResult)
    }

    // MARK: - Step: Extract Candidates

    private func printExtractCandidates(
        domainName: String, spec: String, mapping: GraphExtractor.CandidateMapping
    ) {
        printBanner(
            title: "=== Steiner Extract Candidates | domain: \(domainName) ===",
            spec: spec
        )
        print("Total candidates : \(mapping.candidates.count)  |  Unique nodes : \(Set(mapping.nodeIds).count)\n")

        var orderedNodes: [String] = []
        var grouped: [String: [String]] = [:]
        for (candidate, nodeId) in zip(mapping.candidates, mapping.nodeIds) {
            if grouped[nodeId] == nil {
                orderedNodes.append(nodeId)
                grouped[nodeId] = []
            }
            grouped[nodeId]!.append(candidate)
        }

        for (index, nodeId) in orderedNodes.enumerated() {
            let candidates = grouped[nodeId]!
            let nodeHeader = "[\(String(format: "%3d", index + 1))] \(nodeId)  (\(candidates.count) candidate\(candidates.count == 1 ? "" : "s"))"
            print(nodeHeader.applyingAll(color: .named(.yellow), styles: [.bold]))
            for (i, candidate) in candidates.enumerated() {
                print("       \(String(format: "%2d", i + 1)). \(candidate)")
            }
        }
        print("")
    }

    // MARK: - Step: Candidate Distances

    private func printCandidateDistances(
        domainName: String, spec: String, mapping: GraphExtractor.CandidateMapping
    ) async throws {
        printBanner(
            title: "=== Steiner Candidate Distances | domain: \(domainName) ===",
            spec: spec
        )
        print("Total candidates : \(mapping.candidates.count)  |  Unique nodes : \(Set(mapping.nodeIds).count)\n")

        let embedder = Embedder()
        let distances = try await embedder.loadAndEmbed((spec: spec, candidates: mapping.candidates))

        var triples: [(nodeId: String, candidate: String, distance: Float)] = []
        for (i, distance) in distances.enumerated() {
            triples.append((nodeId: mapping.nodeIds[i], candidate: mapping.candidates[i], distance: distance))
        }
        let sorted = triples.sorted { $0.distance < $1.distance }

        print("Ranked by cosine distance (ascending = more similar):".applyingAll(color: .named(.green), styles: [.bold]))
        for (rank, triple) in sorted.enumerated() {
            let distStr  = String(format: "%.6f", triple.distance)
            let rankStr  = String(format: "%3d", rank + 1)
            let nodeTag  = "[\(triple.nodeId)]".applyingAll(color: .named(.yellow), styles: [.bold])
            print("  \(rankStr). dist=\(distStr)  \(nodeTag)  \(triple.candidate)")
        }
        print("")

        let topKAll = embedder.findTopK(distances: distances, nodeIds: mapping.nodeIds, k: mapping.candidates.count)
        print("Best distance per node (top-\(k) used by Steiner):".applyingAll(color: .named(.green), styles: [.bold]))
        for (rank, entry) in topKAll.enumerated() {
            let distStr = String(format: "%.6f", entry.distance)
            let rankStr = String(format: "%3d", rank + 1)
            let marker  = rank < k ? "✓".applyingAll(color: .named(.green), styles: [.bold])
                                    : " "
            print("  \(rankStr). \(marker) dist=\(distStr)  \(entry.nodeId)")
        }
        print("")
    }

    // MARK: - Step: Top-K Candidates

    private func printTopKCandidates(
        domainName: String, spec: String, mapping: GraphExtractor.CandidateMapping
    ) async throws {
        printBanner(
            title: "=== Top-K Candidates | domain: \(domainName) | k=\(k) ===",
            spec: spec
        )

        let (_, _, allRanked) = try await embedAndRank(spec: spec, mapping: mapping)
        print("Total unique nodes : \(allRanked.count)  |  Selecting top-\(k)\n")

        print("Top-K terminal nodes (selected for Steiner tree):".applyingAll(color: .named(.green), styles: [.bold]))
        for (rank, entry) in allRanked.enumerated() {
            let distStr = String(format: "%.6f", entry.distance)
            let rankStr = String(format: "%3d", rank + 1)
            if rank < k {
                let marker = ">>>".applyingAll(color: .named(.green), styles: [.bold])
                let nodeTag = entry.nodeId.applyingAll(color: .named(.green), styles: [.bold])
                print("  \(rankStr). \(marker) dist=\(distStr)  \(nodeTag)")
            } else {
                print("  \(rankStr).     dist=\(distStr)  \(entry.nodeId)")
            }
        }

        let topKNodes = allRanked.prefix(k).map { $0.nodeId }
        print("\nSelected terminals: [\(topKNodes.joined(separator: ", "))]"
            .applyingAll(color: .named(.green), styles: [.bold]))
        print("")
    }

    // MARK: - Step: Steiner Tree Found

    private func printSteinerTreeFound(
        domainName: String, spec: String,
        graph: MultiDiGraph, mapping: GraphExtractor.CandidateMapping
    ) async throws {
        let (terminals, steinerResult) = try await findSteiner(spec: spec, graph: graph, mapping: mapping)

        printBanner(
            title: "=== Steiner Tree Found | domain: \(domainName) | k=\(k) ===",
            spec: spec
        )

        print("\nTerminals (\(terminals.count)): [\(terminals.joined(separator: ", "))]"
            .applyingAll(color: .named(.green), styles: [.bold]))

        let steinerNodes = steinerResult.nodes.sorted()
        let nonTerminals = steinerNodes.filter { !terminals.contains($0) }
        print("Steiner nodes (\(steinerNodes.count)): [\(steinerNodes.joined(separator: ", "))]"
            .applyingAll(color: .named(.yellow), styles: [.bold]))
        if !nonTerminals.isEmpty {
            print("Steiner nodes (non-terminal): [\(nonTerminals.joined(separator: ", "))]"
                .applyingAll(color: .named(.lightMagenta), styles: [.bold]))
        }
        print("Total cost : \(String(format: "%.4f", steinerResult.totalCost))")
        print("Time       : \(String(format: "%.4f", steinerResult.timeConsumed)) s\n")

        print("Edges (\(steinerResult.edges.count)):".applyingAll(color: .named(.green), styles: [.bold]))
        let sortedEdges = steinerResult.edges.sorted { ($0.0, $0.1) < ($1.0, $1.1) }
        for (idx, edge) in sortedEdges.enumerated() {
            let weightStr = String(format: "%.2f", edge.2)
            let src = edge.0
            let dst = edge.1
            let srcTag = terminals.contains(src) ? src.applyingAll(color: .named(.green), styles: [.bold]) : src
            let dstTag = terminals.contains(dst) ? dst.applyingAll(color: .named(.green), styles: [.bold]) : dst
            print("  \(String(format: "%3d", idx + 1)). \(srcTag) —[\(weightStr)]— \(dstTag)")
        }
        print("")
    }

    // MARK: - Step: Steiner Prompt

    private func printSteinerPrompt(
        domainName: String, spec: String,
        graph: MultiDiGraph, graphExtractor: GraphExtractor, mapping: GraphExtractor.CandidateMapping
    ) async throws {
        let (_, steinerResult) = try await findSteiner(spec: spec, graph: graph, mapping: mapping)

        let classInfos = graphExtractor.extractClassInformation(
            from: graph, steinerResult: steinerResult, onlySteinerNodes: true
        )
        let promptGenerator = PromptGenerator()
        let prompt = promptGenerator.generatePrompt(from: classInfos, spec: spec)

        printBanner(
            title: "=== Steiner Prompt | domain: \(domainName) | k=\(k) ===",
            spec: spec
        )

        print("\nExtracted classes (\(classInfos.count)):".applyingAll(color: .named(.green), styles: [.bold]))
        for (idx, info) in classInfos.enumerated() {
            let attrs = info.attributes.count
            let ops = info.operations.count
            let assocs = info.associations.count
            print("  \(String(format: "%3d", idx + 1)). \(info.className.applyingAll(color: .named(.yellow), styles: [.bold]))  (attrs:\(attrs)  ops:\(ops)  assocs:\(assocs))")

            for attr in info.attributes {
                let typeStr = attr.dataType.map { ": \($0)" } ?? ""
                print("         attr  \(attr.name)\(typeStr)")
            }
            for op in info.operations {
                let retStr = op.returnType.map { ": \($0)" } ?? ""
                print("         op    \(op.name)()\(retStr)")
            }
            for assoc in info.associations {
                let roleStr = assoc.role.map { " [\($0)]" } ?? ""
                print("         assoc → \(assoc.target)\(roleStr) {\(assoc.multiplicity)}")
            }
        }

        if let prompt = prompt {
            print("\n--- System Prompt ---".applyingAll(color: .named(.green), styles: [.bold]))
            print(prompt.system)
            print("\n--- User Prompt ---".applyingAll(color: .named(.green), styles: [.bold]))
            print(prompt.user)
        } else {
            print("\nNo prompt generated (empty class info list).".applyingAll(color: .named(.red), styles: [.bold]))
        }
        print("")
    }

    // MARK: - Step: LLM Call

    private func printLLMCall(
        domainName: String, spec: String,
        graph: MultiDiGraph, graphExtractor: GraphExtractor, mapping: GraphExtractor.CandidateMapping,
        provider: LLMProvider
    ) async throws {
        let (_, steinerResult) = try await findSteiner(spec: spec, graph: graph, mapping: mapping)

        let classInfos = graphExtractor.extractClassInformation(
            from: graph, steinerResult: steinerResult, onlySteinerNodes: true
        )
        let promptGenerator = PromptGenerator()
        guard let prompt = promptGenerator.generatePrompt(from: classInfos, spec: spec) else {
            print("No prompt generated (empty class info list).".applyingAll(color: .named(.red), styles: [.bold]))
            return
        }

        printBanner(
            title: "=== LLM Call | domain: \(domainName) | k=\(k) ===",
            spec: spec
        )

        print("\nCalling LLM (\(type(of: provider)))...".applyingAll(color: .named(.yellow), styles: [.bold]))

        let client = LLMClient(provider: provider)
        let response = try await client.request(prompt: prompt)

        print("\n--- LLM Response ---".applyingAll(color: .named(.green), styles: [.bold]))
        print(response.content)

        print("\n--- Token Usage ---".applyingAll(color: .named(.green), styles: [.bold]))
        print("  Prompt tokens     : \(response.usage.promptTokens)")
        print("  Completion tokens : \(response.usage.completionTokens)")
        print("  Total tokens      : \(response.usage.totalTokens)")
        print("")
    }
}
