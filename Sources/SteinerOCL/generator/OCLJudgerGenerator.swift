//
//  OCLJudgerGenerator.swift
//  ThesisCLI
//
//  Generates prompts for the OCL LLM-As-Judge pipeline.
//

import Foundation

public class OCLJudgerGenerator {

    public init() {}

    /// Generates a prompt for judging an OCL constraint against ground truth.
    /// - Parameters:
    ///   - pumlContent: Raw PUML file content (the full class diagram)
    ///   - spec: Natural language specification
    ///   - oclConstraint: The OCL constraint to judge (from Steiner result)
    ///   - groundTruth: The known-correct OCL constraint for comparison
    /// - Returns: A `Prompt` with system and user messages
    public func generatePrompt(
        pumlContent: String,
        spec: String,
        oclConstraint: String,
        groundTruth: String,
        explain: String
    ) -> Prompt {
        let systemPrompt = """
        As a system designer with expertise in UML modeling and OCL constraints, your role is to think ultra to judge OCL constraints is true or false. The user will provide you with the following information:
        (1) The uml class in puml format
        (2) The specification in natural language.
        (3) The OCL constraint
        (4) The ground truth
        Your objective is to judge a valid OCL constraint True or False according to the provided UML classes, specs, ground truth. If you are not sure, you can mark it as Unknown. OCL may be not as same as the ground truth but as long as its validity and correctness is true, it still marked true. Put your explaination about your decision briefly and consistently in <Explain> tag. Put your answer in <Judge> tag
        """

        let userPrompt = """
        --PUML
        \(pumlContent)

        -- Specs
        \(spec)

        -- OCL
        \(oclConstraint)

        -- Ground Truth
        \(groundTruth)

        -- Explain
        \(explain)
        """

        return (system: systemPrompt, user: userPrompt)
    }
}
