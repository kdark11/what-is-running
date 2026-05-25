import Testing

@testable import WhatIsRunningCore

@Suite("Environment variable name extractor")
struct EnvironmentVariableNameExtractorTests {
    @Test("Extracts relevant environment variable names without values")
    func extractsRelevantNamesWithoutValues() {
        let names = EnvironmentVariableNameExtractor().extractRelevantNames(
            from: "OPENROUTER_API_KEY=sk-secret DEBUG=1 MODEL_NAME=gpt-test python app.py"
        )

        #expect(names == ["MODEL_NAME", "OPENROUTER_API_KEY"])
        #expect(!names.contains { $0.contains("sk-secret") })
        #expect(!names.contains("DEBUG"))
    }

    @Test("Ignores URL assignments and malformed names")
    func ignoresMalformedNames() {
        let names = EnvironmentVariableNameExtractor().extractRelevantNames(
            from: "https://user:pass@example.test OPENAI_API_KEY=secret 1TOKEN=value"
        )

        #expect(names == ["OPENAI_API_KEY"])
    }
}
