import Foundation
import Rainbow

let currentFile = #file
let currentDir = (currentFile as NSString).deletingLastPathComponent
let k = 10  // Number of top results to return
let outputPath = (currentDir as NSString).appendingPathComponent("output/seminar/steiner/")
let specFilePath = (currentDir as NSString).appendingPathComponent("resources/specs/specification.json")
let pathoclOutputPath = (currentDir as NSString).appendingPathComponent("output/seminar/path/")
let umlAugmentationOutputPath = (currentDir as NSString).appendingPathComponent("output/seminar/uml-augmentation/")
let datasetPath = (currentDir as NSString).appendingPathComponent("resources/dataset/miss-out")
let judgeOutputPath = (currentDir as NSString).appendingPathComponent("output/judge-correctness/")
let openAIKey = ""
let model = "gpt-4"

// MARK: - Paths

func datasetPUMLPath(domainName: String) -> String {
    (currentDir as NSString).appendingPathComponent("resources/dataset/\(domainName).puml")
}

private func statisticDirectory() -> String {
    (currentDir as NSString).appendingPathComponent("output/statistic")
}

// MARK: - main

func main() async {
    await runDefaultMainWorkflow()
}


private func runDefaultMainWorkflow() async {
    let domainName = "Airport"
    let spec = "All flight objects must have a duration attribute that is less than four."
    let provider = OpenAIProvider(apiKey: openAIKey, model: model)
    do {
        // --- Production pipelines ---
        // let runner = PipelineRunner(specFilePath: specFilePath, openAIKey: openAIKey, model: model, k: k)
        // try await runner.run(.steiner, domainName: "Airport", outputDirectory: outputPath)

        // --- Steiner debug tools (uncomment one at a time) ---
        let debugger = SteinerDebugger(k: k)
        try await debugger.run(.extractCandidates, domainName: domainName, spec: spec)
        try await debugger.run(.candidateDistances, domainName: domainName, spec: spec)
        try await debugger.run(.topKCandidates, domainName: domainName, spec: spec)
        try await debugger.run(.steinerTreeFound, domainName: domainName, spec: spec)
        try await debugger.run(.steinerPrompt, domainName: domainName, spec: spec)
        try await debugger.run(.llmCall(provider: provider), domainName: domainName, spec: spec)
    } catch {
        print("Error: \(error.localizedDescription)".applyingAll(color: .named(.red), styles: [.bold]))
    }
}


// MARK: - Export PUML to Visualizer

/// Converts a PUML file to graph-data.json for the HTML visualizer.
func exportPUMLToVisualizer(domainName: String) throws {
    let pumlPath = datasetPUMLPath(domainName: domainName)

    guard FileManager.default.fileExists(atPath: pumlPath) else {
        print("PUML file not found: \(pumlPath)".applyingAll(color: .named(.red), styles: [.bold]))
        return
    }

    let converter = PUMLToGraphConverter()
    let graph = try converter.convertFile(filepath: pumlPath)
    let visualizerPath = (currentDir as NSString)
        .appendingPathComponent("visualizer/graph-data.json")

    try graph.exportToJSON(filepath: visualizerPath)
    print("Exported \(domainName) graph → \(visualizerPath)".applyingAll(color: .named(.green), styles: [.bold]))
    print("  Nodes: \(graph.allNodes().count)  Edges: \(graph.allEdges().count)")
}

// Entry point
if #available(macOS 15.0, *) {
    Task {
        await main()
        exit(0)
    }
    RunLoop.main.run()
}
