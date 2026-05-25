import Foundation

public struct ObservedProcess: Equatable, Identifiable, Sendable {
    public let pid: Int32
    public let parentPID: Int32
    public let user: String
    public let commandName: String
    public let executablePath: String?
    public let launchDateDescription: String?
    public let commandSummary: String
    public let isOwnedByCurrentUser: Bool
    public let environmentVariableNames: [String]
    public let processIdentity: ProcessIdentity
    public let activityRootPID: Int32
    public let projectDirectory: ProjectDirectory?

    public init(
        pid: Int32,
        parentPID: Int32,
        user: String,
        commandName: String,
        executablePath: String?,
        launchDateDescription: String?,
        commandSummary: String,
        isOwnedByCurrentUser: Bool,
        environmentVariableNames: [String] = [],
        processIdentity: ProcessIdentity? = nil,
        activityRootPID: Int32? = nil,
        projectDirectory: ProjectDirectory? = nil
    ) {
        self.pid = pid
        self.parentPID = parentPID
        self.user = user
        self.commandName = commandName
        self.executablePath = executablePath
        self.launchDateDescription = launchDateDescription
        self.commandSummary = commandSummary
        self.isOwnedByCurrentUser = isOwnedByCurrentUser
        self.environmentVariableNames = environmentVariableNames
        self.processIdentity = processIdentity ?? ProcessIdentity(
            pid: pid,
            launchDateDescription: launchDateDescription,
            executablePath: executablePath,
            commandSummary: commandSummary,
            commandName: commandName
        )
        self.activityRootPID = activityRootPID ?? pid
        self.projectDirectory = projectDirectory
    }

    public var id: String {
        "process-\(processIdentity.stableID)"
    }

    public var pidSummary: String {
        "PID \(pid)"
    }

    public var ownershipDescription: String {
        isOwnedByCurrentUser ? "Owned by you" : "Owned by \(user)"
    }

    public var detectionContext: ProcessDetectionContext {
        ProcessDetectionContext(
            commandName: commandName,
            commandSummary: commandSummary,
            executablePath: executablePath,
            environmentVariableNames: environmentVariableNames,
            address: nil,
            port: nil
        )
    }

    public var detectionResult: ProcessDetectionResult {
        ProcessDetector().detect(detectionContext)
    }

    public func detectionResult(configuration: ProcessDetectionConfiguration) -> ProcessDetectionResult {
        ProcessDetector(configuration: configuration).detect(detectionContext)
    }

    public var statusDescription: String {
        detectionResult.primaryExplanation
    }

    public func statusDescription(configuration: ProcessDetectionConfiguration) -> String {
        detectionResult(configuration: configuration).primaryExplanation
    }

    public var environmentVariableSummary: String? {
        guard !environmentVariableNames.isEmpty else {
            return nil
        }

        return environmentVariableNames.joined(separator: ", ")
    }

    public var helpText: String {
        [
            "Process: \(pidSummary)",
            "Owner: \(ownershipDescription)",
            "Reason: \(detectionResult.primaryExplanation)",
            projectDirectory.map { "Project: \($0.displayPath)" },
            environmentVariableSummary.map { "Environment: \($0)" },
            launchDateDescription.map { "Started: \($0)" },
            executablePath.map { "Path: \($0)" },
            "Command: \(commandSummary)"
        ]
        .compactMap { $0 }
        .joined(separator: "\n")
    }

    public var canTerminate: Bool {
        isOwnedByCurrentUser
    }

    public var terminationHelpText: String {
        isOwnedByCurrentUser
            ? "Review details before stopping this process."
            : "What Is Running can only stop processes owned by the current user."
    }
}

public struct ObservedProcessGroup: Equatable, Identifiable, Sendable {
    public let id: String
    public let processes: [ObservedProcess]

    public init(processes: [ObservedProcess]) {
        self.processes = processes.sorted { lhs, rhs in lhs.pid < rhs.pid }
        self.id = "observed-group-\(self.processes.first?.pid ?? 0)"
    }

    public var primary: ObservedProcess {
        processes[0]
    }

    public var commandName: String {
        normalizedDisplayName(for: primary.commandName)
    }

    public var pidSummary: String {
        processes.count == 1 ? primary.pidSummary : "\(processes.count) related processes"
    }

    public var pidListDescription: String {
        processes.map(\.pid).map(String.init).joined(separator: ", ")
    }

    public var ownershipDescription: String {
        processes.allSatisfy(\.isOwnedByCurrentUser) ? "Owned by you" : "Mixed ownership"
    }

    public var statusDescription: String {
        primary.statusDescription
    }

    public func statusDescription(configuration: ProcessDetectionConfiguration) -> String {
        primary.statusDescription(configuration: configuration)
    }

    public var environmentVariableSummary: String? {
        let names = processes
            .flatMap(\.environmentVariableNames)
            .uniqued()
            .sorted()

        guard !names.isEmpty else {
            return nil
        }

        return names.joined(separator: ", ")
    }

    public var projectDirectorySummary: String? {
        let projects = processes
            .compactMap(\.projectDirectory)
            .uniqued(by: \.path)
            .sorted { $0.displayPath.localizedCaseInsensitiveCompare($1.displayPath) == .orderedAscending }

        guard !projects.isEmpty else {
            return nil
        }

        return projects.map(\.displayPath).joined(separator: ", ")
    }

    public var commandSummary: String {
        primary.commandSummary
    }

    public var executablePath: String? {
        primary.executablePath
    }

    public var helpText: String {
        [
            "Process: \(pidSummary)",
            "PIDs: \(pidListDescription)",
            "Owner: \(ownershipDescription)",
            "Reason: \(statusDescription)",
            projectDirectorySummary.map { "Project: \($0)" },
            environmentVariableSummary.map { "Environment: \($0)" },
            primary.launchDateDescription.map { "Started: \($0)" },
            executablePath.map { "Path: \($0)" },
            "Command: \(commandSummary)"
        ]
        .compactMap { $0 }
        .joined(separator: "\n")
    }

    public var canTerminate: Bool {
        processes.allSatisfy(\.isOwnedByCurrentUser)
    }

    public var terminationHelpText: String {
        canTerminate
            ? "Review details before stopping this process group."
            : "What Is Running can only stop processes owned by the current user."
    }

    public static func groups(from processes: [ObservedProcess]) -> [ObservedProcessGroup] {
        let grouped = Dictionary(grouping: processes, by: \.activityRootPID)

        return grouped
            .values
            .map(ObservedProcessGroup.init(processes:))
            .sorted { lhs, rhs in
                if lhs.commandName == rhs.commandName {
                    return lhs.primary.pid < rhs.primary.pid
                }

                return lhs.commandName.localizedCaseInsensitiveCompare(rhs.commandName) == .orderedAscending
            }
    }

    private func normalizedDisplayName(for commandName: String) -> String {
        if commandName.localizedCaseInsensitiveContains("codex") {
            return "Codex"
        }

        if commandName.localizedCaseInsensitiveContains("openclaw") {
            return "OpenClaw"
        }

        if commandName.localizedCaseInsensitiveContains("claude") {
            return "Claude Code"
        }

        if commandName.localizedCaseInsensitiveContains("opencode") {
            return "OpenCode"
        }

        return commandName
    }
}
