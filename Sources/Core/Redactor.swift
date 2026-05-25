import Foundation

public struct Redactor: Sendable {
    private let sensitiveNameFragments: [String]

    public init(
        sensitiveNameFragments: [String] = [
            "API_KEY",
            "BEARER",
            "CREDENTIAL",
            "KEY",
            "PASSWORD",
            "SECRET",
            "TOKEN"
        ]
    ) {
        self.sensitiveNameFragments = sensitiveNameFragments
    }

    public func redactEnvironmentValue(name: String, value: String) -> String {
        guard isSensitiveName(name) else {
            return value
        }

        return "<redacted>"
    }

    public func isSensitiveName(_ name: String) -> Bool {
        let uppercasedName = normalizedName(name)
        return sensitiveNameFragments.contains { uppercasedName.contains($0) }
    }

    public func redactCommandSummary(_ command: String) -> String {
        var shouldRedactNextToken = false
        return command
            .split(whereSeparator: \.isWhitespace)
            .map { token -> String in
                let token = String(token)
                if shouldRedactNextToken {
                    shouldRedactNextToken = false
                    return "<redacted>"
                }

                return redactCommandToken(token, shouldRedactNextToken: &shouldRedactNextToken)
            }
            .joined(separator: " ")
    }

    private func redactCommandToken(_ token: String, shouldRedactNextToken: inout Bool) -> String {
        let token = redactURLCredentials(in: token)

        if isBearerMarker(token) {
            shouldRedactNextToken = true
            return token
        }

        let separators: [Character] = ["=", ":"]
        for separator in separators {
            guard let separatorIndex = token.firstIndex(of: separator) else {
                continue
            }

            let name = String(token[..<separatorIndex])
            guard isSensitiveName(name) else {
                continue
            }

            return "\(name)\(separator)<redacted>"
        }

        if isSensitiveFlag(token) {
            shouldRedactNextToken = true
            return token
        }

        if isSensitiveName(token) {
            return "<redacted>"
        }

        return token
    }

    private func normalizedName(_ name: String) -> String {
        name
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            .replacingOccurrences(of: "-", with: "_")
            .uppercased()
    }

    private func isSensitiveFlag(_ token: String) -> Bool {
        token.hasPrefix("-") && isSensitiveName(token)
    }

    private func isBearerMarker(_ token: String) -> Bool {
        token.trimmingCharacters(in: CharacterSet(charactersIn: ":")).lowercased() == "bearer"
    }

    private func redactURLCredentials(in token: String) -> String {
        guard let schemeRange = token.range(of: "://"),
              let atIndex = token[schemeRange.upperBound...].firstIndex(of: "@")
        else {
            return token
        }

        let credentials = token[schemeRange.upperBound..<atIndex]
        guard credentials.contains(":") else {
            return token
        }

        return String(token[..<schemeRange.upperBound])
            + "<redacted>@"
            + String(token[token.index(after: atIndex)...])
    }
}
