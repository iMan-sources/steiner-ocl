import Foundation
import Rainbow

// MARK: - Pipeline Kind

enum PipelineKind {
    case steiner
}

// MARK: - Pipeline Runner

struct PipelineRunner {

    private let specFilePath: String
    private let openAIKey: String
    private let model: String
    private let k: Int

    init(specFilePath: String, openAIKey: String, model: String, k: Int) {
        self.specFilePath = specFilePath
        self.openAIKey = openAIKey
        self.model = model
        self.k = k
    }

    func run(_ kind: PipelineKind, domainName: String, outputDirectory: String) async throws {
        let specParser = SpecParser()
        let domains = try specParser.parse(fromFilePath: specFilePath)
        guard let domain = domains.first(where: { $0.name == domainName }) else {
            throw NSError(
                domain: "ThesisCLI",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Domain not found in specification.json: \(domainName)"]
            )
        }

        let pumlPath = datasetPUMLPath(domainName: domain.name)
        let specs = domain.specifications.map(\.naturalLanguage)
        let provider = OpenAIProvider(apiKey: openAIKey, model: model)

        switch kind {
        case .steiner:
            print("SteinerOCL | domain=\(domain.name) | k=\(k) | output=\(outputDirectory)"
                .applyingAll(color: .named(.green), styles: [.bold]))
            let processor = Processor(k: k)
            await processor.runAll(
                with: pumlPath, for: specs,
                domainName: domain.name,
                outputDirectory: outputDirectory,
                provider: provider
            )

}
    }
}
