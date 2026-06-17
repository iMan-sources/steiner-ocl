//
//  Automator.swift
//  ThesisCLI
//
//  Created by Le Anh on 29/1/26.
//

import Rainbow

public class Processor {
    
    private let converter = PUMLToGraphConverter()
    private let graphExtractor = GraphExtractor()
    private let embedder = Embedder()
    
    private var k: Int = 5
    
    public init(k: Int) {
        self.k = k
    }
    
    public func run(with pumlPath: String?,
                    for spec: String?,
                    outputDirectory: String? = nil,
                    provider: LLMProvider = OpenAIProvider()) async {
        guard let pumlPath = pumlPath, let spec = spec else {
            return
        }
        if let payload = await runOneSpec(pumlPath: pumlPath, spec: spec, provider: provider) {
            saveResult(pumlPath: pumlPath,
                       spec: spec,
                       payload: payload,
                       outputDirectory: outputDirectory)
        }
    }
    
    /// Runs the Steiner pipeline for multiple specs, collects results, and saves once per domain.
    public func runAll(with pumlPath: String?,
                       for specs: [String],
                       domainName: String,
                       outputDirectory: String? = nil, 
                       provider: LLMProvider = OpenAIProvider()) async {
        guard let pumlPath = pumlPath else { return }
        var specifications: [SteinerSpecification] = []
        for spec in specs {
            if let payload = await runOneSpec(pumlPath: pumlPath, spec: spec, provider: provider) {
                specifications.append(SteinerSpecification(spec: spec, result: payload))
            }
        }
        guard let outputDir = outputDirectory else { return }
        do {
            try SteinerResultSaver.save(domain: domainName,
                                        specifications: specifications,
                                        outputDirectory: outputDir)
        } catch {
            print("Failed to save Steiner result: \(error.localizedDescription)".applyingAll(color: .named(.red), styles: [.bold]))
        }
    }
    
    /// Runs the pipeline for one spec and returns the payload, or nil on failure.
    private func runOneSpec(pumlPath: String, spec: String, provider: LLMProvider) async -> SteinerResultPayload? {
        do {
            let graph = try convertPumlToGraph(filepath: pumlPath)
            guard let mapping = extractCandidates(from: graph) else {
                return nil
            }
            let distances = try await embedCandidates(spec: spec, candidates: mapping.candidates)
            let (topK, undirectedGraph) = findTopKNodes(distances: distances,
                                                        nodeIds: mapping.nodeIds,
                                                        graph: graph)
            let steinerResult = findSteinerTree(topK: topK, graph: undirectedGraph)
            let classInfos = extractClassInformation(from: graph, steinerResult: steinerResult)
            guard let prompt = generatePrompt(from: classInfos, spec: spec) else {
                return nil
            }
            let (oclConstraint, usage) = try await requestOCLConstraint(prompt: prompt, provider: provider)
            return SteinerResultPayload(
                spec: spec,
                kNodes: topK.map { $0.nodeId },
                steinerFoundTime: steinerResult.timeConsumed,
                steinerNodes: steinerResult.nodes.sorted(),
                prompt: prompt.user,
                oclConstraint: oclConstraint,
                promptTokens: usage.promptTokens,
                completionTokens: usage.completionTokens,
                totalTokens: usage.totalTokens
            )
        } catch {
            print("Pipeline error: \(error.localizedDescription)".applyingAll(color: .named(.red), styles: [.bold]))
            return nil
        }
    }
    
    // MARK: - Step 1: Convert PUML file to graph
    private func convertPumlToGraph(filepath: String) throws -> MultiDiGraph {
        return try converter.convertFile(filepath: filepath)
    }
    
    // MARK: - Step 2: Extract desc candidates from graph nodes
    private func extractCandidates(from graph: MultiDiGraph) -> GraphExtractor.CandidateMapping? {
        let mapping = graphExtractor.extractDesc(from: graph)
        guard !mapping.candidates.isEmpty else {
            print("No candidates found in graph".applyingAll(color: .named(.red), styles: [.bold]))
            return nil
        }
        return mapping
    }
    
    // MARK: - Step 3: Embed candidates and compute distances
    private func embedCandidates(spec: String, candidates: [String]) async throws -> [Float] {
        let input: Embedder.EmbedderInput = (spec: spec, candidates: candidates)
        return try await embedder.loadAndEmbed(input)
    }
    
    // MARK: - Step 4: Find top-k unique nodes with minimum distance
    private func findTopKNodes(distances: [Float],
                               nodeIds: [String],
                               graph: MultiDiGraph) -> (topK: [(nodeId: String, distance: Float)],
                                                        undirectedGraph: UndirectedWeightedGraph) {
        let topK = embedder.findTopK(distances: distances, nodeIds: nodeIds, k: self.k)
        let undirectedGraph = graph.toUndirectedWeightedGraph()
        return (topK, undirectedGraph)
    }
    
    // MARK: - Step 5: Find Steiner tree covering top-k nodes
    private func findSteinerTree(topK: [(nodeId: String, distance: Float)],
                                 graph: UndirectedWeightedGraph) -> SteinerTreeResult {
        print("\n--- Steiner Tree for Top \(k) Nodes ---".applyingAll(color: .named(.green), styles: [.bold]))
        let terminalNodes = topK.map { $0.nodeId }
        let steinerFinder = SteinerTreeFinder(graph: graph)
        return steinerFinder.findSteinerTree(terminals: terminalNodes)
    }
    
    // MARK: - Step 6: Extract class information from Steiner tree
    private func extractClassInformation(from graph: MultiDiGraph,
                                         steinerResult: SteinerTreeResult) -> [ClassInfo] {
        return graphExtractor.extractClassInformation(from: graph,
                                                      steinerResult: steinerResult,
                                                      onlySteinerNodes: true)
    }
    
    // MARK: - Step 7: Generate prompt for LLM
    private func generatePrompt(from classInfos: [ClassInfo], spec: String) -> Prompt? {
        print("\n--- Prompt ---".applyingAll(color: .named(.green), styles: [.bold]))
        let promptGenerator = PromptGenerator()
        guard let prompt = promptGenerator.generatePrompt(from: classInfos, spec: spec) else {
            print("Prompt is nil".applyingAll(color: .named(.lightRed), styles: [.bold]))
            return nil
        }
        print(prompt.user.applyingAll(color: .named(.yellow), styles: [.bold]))
        return prompt
    }
    
    // MARK: - Step 8: Call LLM to generate OCL constraint
    private func requestOCLConstraint(prompt: Prompt, provider: LLMProvider) async throws -> (content: String, usage: LLMUsage) {
        let llm = LLMClient(provider: provider)
        let result = try await llm.request(prompt: prompt)
        
        print("\n--- LLM Response ---".applyingAll(color: .named(.green), styles: [.bold]))
        print(result.content.applyingAll(color: .named(.yellow), styles: [.bold]))
        
        return (result.content, result.usage)
    }
    
    // MARK: - Step 9: Save result to JSON when output directory is set
    private func saveResult(pumlPath: String,
                            spec: String,
                            payload: SteinerResultPayload,
                            outputDirectory: String?) {
        guard let outputDir = outputDirectory else {
            return
        }
        let domain = SteinerResultSaver.domainFromPumlPath(pumlPath)
        do {
            try SteinerResultSaver.save(domain: domain, spec: spec, payload: payload, outputDirectory: outputDir)
        } catch {
            print("Failed to save Steiner result: \(error.localizedDescription)".applyingAll(color: .named(.red), styles: [.bold]))
        }
    }
}
