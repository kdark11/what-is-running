import Testing

@testable import WhatIsRunningCore

@Suite("Redactor")
struct RedactorTests {
    @Test("Redacts common secret-like environment values")
    func redactsSecretValues() {
        let redactor = Redactor()

        #expect(redactor.redactEnvironmentValue(name: "OPENROUTER_API_KEY", value: "sk-or-secret") == "<redacted>")
        #expect(redactor.redactEnvironmentValue(name: "ANTHROPIC_AUTH_TOKEN", value: "token-value") == "<redacted>")
        #expect(redactor.redactEnvironmentValue(name: "DATABASE_PASSWORD", value: "password-value") == "<redacted>")
    }

    @Test("Leaves non-sensitive environment values intact")
    func leavesNonSensitiveValues() {
        let redactor = Redactor()

        #expect(redactor.redactEnvironmentValue(name: "SHELL", value: "/bin/zsh") == "/bin/zsh")
        #expect(redactor.redactEnvironmentValue(name: "PROJECT_NAME", value: "What Is Running") == "What Is Running")
    }

    @Test("Redacts secret-like command tokens")
    func redactsCommandSummaryTokens() {
        let redactor = Redactor()
        let command = "node server.js OPENROUTER_API_KEY=secret --name demo token:abc123"

        #expect(redactor.redactCommandSummary(command) == "node server.js OPENROUTER_API_KEY=<redacted> --name demo token:<redacted>")
    }

    @Test("Redacts flag-style secret values")
    func redactsFlagStyleSecretValues() {
        let redactor = Redactor()
        let command = "codex --api-key sk-test --auth-token=tok-test bearer abc123 --name demo"

        #expect(redactor.redactCommandSummary(command) == "codex --api-key <redacted> --auth-token=<redacted> bearer <redacted> --name demo")
    }

    @Test("Redacts credentials embedded in URLs")
    func redactsCredentialsEmbeddedInURLs() {
        let redactor = Redactor()
        let command = "curl https://user:password@example.test/path --name demo"

        #expect(redactor.redactCommandSummary(command) == "curl https://<redacted>@example.test/path --name demo")
    }
}
