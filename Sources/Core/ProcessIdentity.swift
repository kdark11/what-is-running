import Foundation

public struct ProcessIdentity: Equatable, Hashable, Sendable {
    public let pid: Int32
    public let launchDateDescription: String?
    public let executablePath: String?
    public let commandFingerprint: String

    public init(
        pid: Int32,
        launchDateDescription: String?,
        executablePath: String?,
        commandSummary: String?,
        commandName: String
    ) {
        self.pid = pid
        self.launchDateDescription = launchDateDescription
        self.executablePath = executablePath
        self.commandFingerprint = Self.fingerprint(
            values: [
                commandSummary,
                executablePath,
                commandName
            ]
            .compactMap { $0 }
        )
    }

    public var stableID: String {
        [
            String(pid),
            launchDateDescription ?? "unknown-start",
            executablePath ?? "unknown-path",
            commandFingerprint
        ].joined(separator: "|")
    }

    private static func fingerprint(values: [String]) -> String {
        let normalized = values
            .joined(separator: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .lowercased()

        var hash: UInt64 = 0xcbf29ce484222325
        for byte in normalized.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }

        return String(hash, radix: 16)
    }
}
