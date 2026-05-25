import Foundation

public struct ChildProcess: Equatable, Sendable {
    public let pid: Int32
    public let parentPID: Int32
    public let user: String
    public let commandSummary: String

    public init(pid: Int32, parentPID: Int32, user: String, commandSummary: String) {
        self.pid = pid
        self.parentPID = parentPID
        self.user = user
        self.commandSummary = commandSummary
    }
}

public struct ProcessTreeRecord: Equatable, Sendable {
    public let pid: Int32
    public let parentPID: Int32
    public let user: String
    public let command: String

    public init(pid: Int32, parentPID: Int32, user: String, command: String) {
        self.pid = pid
        self.parentPID = parentPID
        self.user = user
        self.command = command
    }
}

public struct ObservedProcessRecord: Equatable, Sendable {
    public let pid: Int32
    public let parentPID: Int32
    public let user: String
    public let launchDateDescription: String?
    public let command: String

    public init(
        pid: Int32,
        parentPID: Int32,
        user: String,
        launchDateDescription: String?,
        command: String
    ) {
        self.pid = pid
        self.parentPID = parentPID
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

        return URL(fileURLWithPath: String(firstToken)).lastPathComponent
    }
}
