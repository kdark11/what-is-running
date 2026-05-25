import Foundation

public struct EnvironmentVariableNameExtractor: Sendable {
    private let relevantNameFragments: [String]

    public init(
        relevantNameFragments: [String] = [
            "OPENROUTER",
            "OPENAI",
            "ANTHROPIC",
            "MODEL",
            "API_KEY"
        ]
    ) {
        self.relevantNameFragments = relevantNameFragments
    }

    public func extractRelevantNames(from command: String) -> [String] {
        command
            .split(whereSeparator: \.isWhitespace)
            .compactMap { extractName(from: String($0)) }
            .filter(isRelevantName)
            .uniqued()
            .sorted()
    }

    private func extractName(from token: String) -> String? {
        guard let separatorIndex = token.firstIndex(of: "=") else {
            return nil
        }

        let name = String(token[..<separatorIndex])
        guard isEnvironmentName(name) else {
            return nil
        }

        return name.uppercased()
    }

    private func isEnvironmentName(_ value: String) -> Bool {
        guard let firstCharacter = value.first,
              firstCharacter == "_" || firstCharacter.isLetter else {
            return false
        }

        return value.allSatisfy { character in
            character == "_" || character.isLetter || character.isNumber
        }
    }

    private func isRelevantName(_ name: String) -> Bool {
        let uppercasedName = name.uppercased()
        return relevantNameFragments.contains { uppercasedName.contains($0) }
    }
}
