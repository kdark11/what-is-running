import Foundation

public struct PortListener: Equatable, Identifiable, Sendable {
    public let id: String
    public let commandName: String
    public let pid: Int32
    public let user: String
    public let address: String
    public let port: Int
    public let protocolName: String
    public let executablePath: String?
    public let launchDateDescription: String?
    public let commandSummary: String?
    public let isOwnedByCurrentUser: Bool
    public let childProcesses: [ChildProcess]
    public let environmentVariableNames: [String]
    public let processIdentity: ProcessIdentity
    public let projectDirectory: ProjectDirectory?

    public init(
        commandName: String,
        pid: Int32,
        user: String,
        address: String,
        port: Int,
        protocolName: String = "TCP",
        executablePath: String? = nil,
        launchDateDescription: String? = nil,
        commandSummary: String? = nil,
        isOwnedByCurrentUser: Bool,
        childProcesses: [ChildProcess] = [],
        environmentVariableNames: [String] = [],
        processIdentity: ProcessIdentity? = nil,
        projectDirectory: ProjectDirectory? = nil
    ) {
        self.commandName = commandName
        self.pid = pid
        self.user = user
        self.address = address
        self.port = port
        self.protocolName = protocolName
        self.executablePath = executablePath
        self.launchDateDescription = launchDateDescription
        self.commandSummary = commandSummary
        self.isOwnedByCurrentUser = isOwnedByCurrentUser
        self.childProcesses = childProcesses
        self.environmentVariableNames = environmentVariableNames
        self.processIdentity = processIdentity ?? ProcessIdentity(
            pid: pid,
            launchDateDescription: launchDateDescription,
            executablePath: executablePath,
            commandSummary: commandSummary,
            commandName: commandName
        )
        self.projectDirectory = projectDirectory
        self.id = [
            self.processIdentity.stableID,
            address,
            String(port),
            protocolName
        ].joined(separator: "|")
    }

    public var endpointDescription: String {
        "\(address):\(port)"
    }

    public var friendlyEndpointDescription: String {
        LocalPortAddress.friendlyEndpointDescription(address: address, port: port)
    }

    public var ownershipDescription: String {
        isOwnedByCurrentUser ? "Owned by you" : "Owned by \(user)"
    }

    public var groupingKey: String {
        [
            address,
            String(port),
            protocolName,
            commandName,
            commandSummary ?? executablePath ?? user
        ].joined(separator: "|")
    }

    public var detectionContext: ProcessDetectionContext {
        ProcessDetectionContext(
            commandName: commandName,
            commandSummary: commandSummary,
            executablePath: executablePath,
            environmentVariableNames: environmentVariableNames,
            address: address,
            port: port
        )
    }
}
