import Foundation

public struct ProcessMetadata: Equatable, Sendable {
    public let pid: Int32
    public let user: String
    public let launchDateDescription: String?
    public let command: String

    public init(
        pid: Int32,
        user: String,
        launchDateDescription: String?,
        command: String
    ) {
        self.pid = pid
        self.user = user
        self.launchDateDescription = launchDateDescription
        self.command = command
    }

    public var executablePath: String? {
        guard let firstToken = command.split(separator: " ").first else {
            return nil
        }

        let value = String(firstToken)
        return value.hasPrefix("/") ? value : nil
    }

    public var commandName: String {
        guard let firstToken = command.split(separator: " ").first else {
            return "Unknown"
        }

        let value = String(firstToken)
        return URL(fileURLWithPath: value).lastPathComponent
    }
}
