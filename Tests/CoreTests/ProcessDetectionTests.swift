import Testing

@testable import WhatIsRunningCore

@Suite("Process detection")
struct ProcessDetectionTests {
    @Test("Explains localhost listeners without treating endpoint alone as attention-worthy")
    func explainsLocalhostEndpoint() {
        let result = ProcessDetector().detect(ProcessDetectionContext(
            commandName: "ControlCe",
            commandSummary: "/System/Library/CoreServices/ControlCenter",
            executablePath: "/System/Library/CoreServices/ControlCenter",
            address: "127.0.0.1",
            port: 5000
        ))

        #expect(result.explanations == ["Listening on localhost port 5000"])
        #expect(result.isAttentionWorthy == false)
    }

    @Test("Flags known agent command patterns")
    func flagsKnownAgentCommandPatterns() {
        let result = ProcessDetector().detect(ProcessDetectionContext(
            commandName: "codex",
            commandSummary: "/Applications/Codex.app/Contents/Resources/codex app-server",
            executablePath: "/Applications/Codex.app/Contents/Resources/codex",
            address: "127.0.0.1",
            port: 57151
        ))

        #expect(result.isAttentionWorthy)
        #expect(result.attentionExplanations == ["Command name matches known agent tool"])
    }

    @Test("Flags provider hints without exposing values")
    func flagsProviderHints() {
        let result = ProcessDetector().detect(ProcessDetectionContext(
            commandName: "python",
            commandSummary: "/opt/homebrew/bin/python app.py OPENROUTER_API_KEY=<redacted>",
            executablePath: "/opt/homebrew/bin/python",
            address: "127.0.0.1",
            port: 5001
        ))

        #expect(result.isAttentionWorthy)
        #expect(result.explanations.contains("Command contains OPENROUTER provider hint"))
        #expect(!result.explanations.contains { $0.contains("secret") })
    }

    @Test("Does not flag generic model words in process names")
    func doesNotFlagGenericModelWords() {
        let result = ProcessDetector().detect(ProcessDetectionContext(
            commandName: "modelcatalogd",
            commandSummary: "/System/Library/PrivateFrameworks/ModelCatalog.framework/modelcatalogd",
            executablePath: "/System/Library/PrivateFrameworks/ModelCatalog.framework/modelcatalogd",
            address: nil,
            port: nil
        ))

        #expect(!result.isAttentionWorthy)
    }

    @Test("Does not flag local development runtimes without a listening port")
    func doesNotFlagLocalDevelopmentRuntimeWithoutPort() {
        let result = ProcessDetector().detect(ProcessDetectionContext(
            commandName: "python",
            commandSummary: "/opt/homebrew/bin/python script.py",
            executablePath: "/opt/homebrew/bin/python",
            address: nil,
            port: nil
        ))

        #expect(!result.isAttentionWorthy)
        #expect(result.explanations == ["Command matches local development runtime"])
    }

    @Test("Flags local development runtimes with a listening port")
    func flagsLocalDevelopmentRuntimeWithPort() {
        let result = ProcessDetector().detect(ProcessDetectionContext(
            commandName: "python",
            commandSummary: "/opt/homebrew/bin/python app.py",
            executablePath: "/opt/homebrew/bin/python",
            address: "127.0.0.1",
            port: 5001
        ))

        #expect(result.isAttentionWorthy)
        #expect(result.attentionExplanations == ["Command matches local development runtime"])
    }

    @Test("Ignores disabled agent tools")
    func ignoresDisabledAgentTools() {
        let result = ProcessDetector(configuration: ProcessDetectionConfiguration(enabledAgentToolIDs: []))
            .detect(ProcessDetectionContext(
                commandName: "codex",
                commandSummary: "/Applications/Codex.app/Contents/Resources/codex app-server",
                executablePath: "/Applications/Codex.app/Contents/Resources/codex",
                address: nil,
                port: nil
            ))

        #expect(!result.isAttentionWorthy)
    }

    @Test("Does not flag application wrappers only because their path contains a tool name")
    func doesNotFlagApplicationWrapperPathToolNames() {
        let result = ProcessDetector().detect(ProcessDetectionContext(
            commandName: "Electron",
            commandSummary: "/Applications/Claude.app/Contents/MacOS/Electron --type=renderer",
            executablePath: "/Applications/Claude.app/Contents/MacOS/Electron",
            address: nil,
            port: nil
        ))

        #expect(!result.isAttentionWorthy)
    }

    @Test("Flags environment variable names without values")
    func flagsEnvironmentVariableNames() {
        let result = ProcessDetector().detect(ProcessDetectionContext(
            commandName: "server",
            commandSummary: "/usr/local/bin/server",
            executablePath: "/usr/local/bin/server",
            environmentVariableNames: ["ANTHROPIC_API_KEY"],
            address: "127.0.0.1",
            port: 7000
        ))

        #expect(result.isAttentionWorthy)
        #expect(result.attentionExplanations == ["Environment contains Anthropic-related variable name"])
        #expect(!result.explanations.contains { $0.contains("secret") })
    }

    @Test("Does not match command patterns inside longer words")
    func doesNotMatchInsideLongerWords() {
        let result = ProcessDetector().detect(ProcessDetectionContext(
            commandName: "containermanagerd",
            commandSummary: "/usr/libexec/containermanagerd --runmode=agent",
            executablePath: "/usr/libexec/containermanagerd",
            address: nil,
            port: nil
        ))

        #expect(!result.isAttentionWorthy)
    }
}
