import Foundation

public struct ProcessDetectionResult: Equatable, Sendable {
    public let explanations: [String]
    public let attentionExplanations: [String]

    public init(explanations: [String], attentionExplanations: [String]) {
        self.explanations = explanations
        self.attentionExplanations = attentionExplanations
    }

    public var isAttentionWorthy: Bool {
        !attentionExplanations.isEmpty
    }

    public var primaryExplanation: String {
        attentionExplanations.first ?? explanations.first ?? "No developer or agent signals detected."
    }
}

public struct ProcessDetectionContext: Equatable, Sendable {
    public let commandName: String
    public let commandSummary: String?
    public let executablePath: String?
    public let environmentVariableNames: [String]
    public let address: String?
    public let port: Int?

    public init(
        commandName: String,
        commandSummary: String?,
        executablePath: String?,
        environmentVariableNames: [String] = [],
        address: String?,
        port: Int?
    ) {
        self.commandName = commandName
        self.commandSummary = commandSummary
        self.executablePath = executablePath
        self.environmentVariableNames = environmentVariableNames
        self.address = address
        self.port = port
    }

    public var friendlyEndpointDescription: String {
        LocalPortAddress.friendlyEndpointDescription(address: address, port: port)
    }

    var searchableText: String {
        [
            commandName,
            commandSummary,
            executablePath
        ]
        .compactMap { $0 }
        .joined(separator: " ")
        .lowercased()
    }

    var commandIdentitySearchableText: String {
        var values = [commandName]

        if let executablePath {
            values.append(Self.lastPathComponent(from: executablePath))
        }

        if let commandSummary {
            values.append(contentsOf: commandSummary
                .split(whereSeparator: \.isWhitespace)
                .map(String.init)
                .map(Self.lastPathComponent))
        }

        return values
            .joined(separator: " ")
            .lowercased()
    }

    private static func lastPathComponent(from value: String) -> String {
        value
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            .split(separator: "/")
            .last
            .map(String.init) ?? value
    }
}

public struct ProcessDetectionConfiguration: Equatable, Sendable {
    public let enabledAgentToolIDs: Set<String>

    public init(enabledAgentToolIDs: Set<String> = Set(AgentTool.knownTools.map(\.id))) {
        self.enabledAgentToolIDs = enabledAgentToolIDs
    }

    public static let `default` = ProcessDetectionConfiguration()
}

public protocol ProcessDetectionRule: Sendable {
    func signal(for context: ProcessDetectionContext) -> ProcessDetectionSignal?
}

public struct ProcessDetectionSignal: Equatable, Sendable {
    public let explanation: String
    public let isAttentionSignal: Bool

    public init(explanation: String, isAttentionSignal: Bool) {
        self.explanation = explanation
        self.isAttentionSignal = isAttentionSignal
    }
}

public struct ListeningEndpointDetectionRule: ProcessDetectionRule {
    public init() {}

    public func signal(for context: ProcessDetectionContext) -> ProcessDetectionSignal? {
        guard let address = context.address,
              let port = context.port,
              let localAddress = LocalPortAddress(rawValue: address) else {
            return nil
        }

        return ProcessDetectionSignal(
            explanation: "Listening on \(localAddress.endpointDisplayName) port \(port)",
            isAttentionSignal: false
        )
    }
}

public struct CommandPatternDetectionRule: ProcessDetectionRule {
    public let patterns: [CommandPattern]

    public init(patterns: [CommandPattern] = CommandPattern.defaultAgentPatterns) {
        self.patterns = patterns
    }

    public func signal(for context: ProcessDetectionContext) -> ProcessDetectionSignal? {
        let searchableText = context.commandIdentitySearchableText
        guard let match = patterns.first(where: { $0.matches(searchableText) }) else {
            return nil
        }

        return ProcessDetectionSignal(explanation: match.explanation, isAttentionSignal: true)
    }
}

public struct LocalDevelopmentRuntimeDetectionRule: ProcessDetectionRule {
    public let patterns: [CommandPattern]

    public init(patterns: [CommandPattern] = CommandPattern.defaultLocalDevelopmentPatterns) {
        self.patterns = patterns
    }

    public func signal(for context: ProcessDetectionContext) -> ProcessDetectionSignal? {
        let searchableText = context.searchableText
        guard let match = patterns.first(where: { $0.matches(searchableText) }) else {
            return nil
        }

        return ProcessDetectionSignal(
            explanation: match.explanation,
            isAttentionSignal: context.port != nil
        )
    }
}

public struct ProviderHintDetectionRule: ProcessDetectionRule {
    private let providerHints: [String]

    public init(providerHints: [String] = ["openrouter", "openai", "anthropic", "api_key"]) {
        self.providerHints = providerHints
    }

    public func signal(for context: ProcessDetectionContext) -> ProcessDetectionSignal? {
        let searchableText = context.searchableText
        guard let match = providerHints.first(where: { searchableText.contains($0) }) else {
            return nil
        }

        return ProcessDetectionSignal(
            explanation: "Command contains \(match.uppercased()) provider hint",
            isAttentionSignal: true
        )
    }
}

public struct EnvironmentVariableNameDetectionRule: ProcessDetectionRule {
    public init() {}

    public func signal(for context: ProcessDetectionContext) -> ProcessDetectionSignal? {
        guard let name = context.environmentVariableNames.first else {
            return nil
        }

        return ProcessDetectionSignal(
            explanation: "Environment contains \(providerDescription(for: name))-related variable name",
            isAttentionSignal: true
        )
    }

    private func providerDescription(for name: String) -> String {
        let uppercasedName = name.uppercased()
        if uppercasedName.contains("OPENROUTER") {
            return "OpenRouter"
        }

        if uppercasedName.contains("OPENAI") {
            return "OpenAI"
        }

        if uppercasedName.contains("ANTHROPIC") {
            return "Anthropic"
        }

        if uppercasedName.contains("MODEL") {
            return "model"
        }

        return "API key"
    }
}

public struct ProcessDetector: Sendable {
    private let rules: [any ProcessDetectionRule]

    public init(configuration: ProcessDetectionConfiguration = .default) {
        self.init(rules: [
            ListeningEndpointDetectionRule(),
            CommandPatternDetectionRule(patterns: CommandPattern.agentPatterns(enabledToolIDs: configuration.enabledAgentToolIDs)),
            LocalDevelopmentRuntimeDetectionRule(),
            ProviderHintDetectionRule(),
            EnvironmentVariableNameDetectionRule()
        ])
    }

    public init(rules: [any ProcessDetectionRule]) {
        self.rules = rules
    }

    public func detect(_ context: ProcessDetectionContext) -> ProcessDetectionResult {
        let signals = rules.compactMap { $0.signal(for: context) }
        return ProcessDetectionResult(
            explanations: signals.map(\.explanation).uniqued(),
            attentionExplanations: signals
                .filter(\.isAttentionSignal)
                .map(\.explanation)
                .uniqued()
        )
    }
}

public struct AgentTool: Equatable, Identifiable, Sendable {
    public let id: String
    public let displayName: String
    public let matchTexts: [String]

    public init(id: String, displayName: String, matchTexts: [String]) {
        self.id = id
        self.displayName = displayName
        self.matchTexts = matchTexts
    }

    public static let knownTools: [AgentTool] = [
        AgentTool(id: "codex", displayName: "Codex", matchTexts: ["codex", "@openai/codex"]),
        AgentTool(id: "openclaw", displayName: "OpenClaw", matchTexts: ["openclaw"]),
        AgentTool(id: "claude", displayName: "Claude Code", matchTexts: ["claude"]),
        AgentTool(id: "opencode", displayName: "OpenCode", matchTexts: ["opencode"])
    ]
}

public struct CommandPattern: Equatable, Sendable {
    public let matchText: String
    public let explanation: String

    public init(matchText: String, explanation: String) {
        self.matchText = matchText.lowercased()
        self.explanation = explanation
    }

    public func matches(_ value: String) -> Bool {
        if matchText.contains(" ") {
            return value.contains(matchText)
        }

        let escapedMatch = NSRegularExpression.escapedPattern(for: matchText)
        let pattern = "(^|[^a-z0-9_])\(escapedMatch)([^a-z0-9_]|$)"
        return value.range(of: pattern, options: .regularExpression) != nil
    }

    public static func agentPatterns(enabledToolIDs: Set<String>) -> [CommandPattern] {
        AgentTool.knownTools
            .filter { enabledToolIDs.contains($0.id) }
            .flatMap { tool in
                tool.matchTexts.map {
                    CommandPattern(matchText: $0, explanation: "Command name matches known agent tool")
                }
            }
    }

    public static let defaultAgentPatterns: [CommandPattern] = agentPatterns(
        enabledToolIDs: Set(AgentTool.knownTools.map(\.id))
    )

    public static let defaultLocalDevelopmentPatterns: [CommandPattern] = [
        CommandPattern(matchText: "node", explanation: "Command matches local development runtime"),
        CommandPattern(matchText: "python", explanation: "Command matches local development runtime"),
        CommandPattern(matchText: "bun", explanation: "Command matches local development runtime"),
        CommandPattern(matchText: "deno", explanation: "Command matches local development runtime"),
        CommandPattern(matchText: "uvicorn", explanation: "Command matches local development server"),
        CommandPattern(matchText: "cargo", explanation: "Command matches local development runtime"),
        CommandPattern(matchText: "go run", explanation: "Command matches local development runtime"),
        CommandPattern(matchText: "npm", explanation: "Command matches local development server"),
        CommandPattern(matchText: "pnpm", explanation: "Command matches local development server"),
        CommandPattern(matchText: "yarn", explanation: "Command matches local development server")
    ]
}
