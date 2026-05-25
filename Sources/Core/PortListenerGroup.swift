import Foundation

public struct PortListenerGroup: Equatable, Identifiable, Sendable {
    public let id: String
    public let listeners: [PortListener]

    public init(listeners: [PortListener]) {
        self.listeners = listeners.sorted { lhs, rhs in
            if lhs.pid == rhs.pid {
                return lhs.endpointDescription < rhs.endpointDescription
            }

            return lhs.pid < rhs.pid
        }
        self.id = self.listeners.first?.groupingKey ?? UUID().uuidString
    }

    public var primary: PortListener {
        listeners[0]
    }

    public var commandName: String {
        primary.commandName
    }

    public var endpointDescription: String {
        primary.friendlyEndpointDescription
    }

    public var rawEndpointDescription: String {
        primary.endpointDescription
    }

    public var processCount: Int {
        Set(listeners.map(\.pid)).count
    }

    public var pidSummary: String {
        let pids = Set(listeners.map(\.pid)).sorted()
        if pids.count == 1, let pid = pids.first {
            return "PID \(pid)"
        }

        return "\(pids.count) processes"
    }

    public var pidListDescription: String {
        Set(listeners.map(\.pid))
            .sorted()
            .map(String.init)
            .joined(separator: ", ")
    }

    public var portListDescription: String {
        listeners
            .map(\.friendlyEndpointDescription)
            .uniqued()
            .joined(separator: ", ")
    }

    public var childProcesses: [ChildProcess] {
        listeners
            .flatMap(\.childProcesses)
            .uniqued(by: \.pid)
            .sorted { $0.pid < $1.pid }
    }

    public var childProcessSummary: String {
        let children = childProcesses
        guard !children.isEmpty else {
            return "No related child processes found."
        }

        return children
            .prefix(5)
            .map { "PID \($0.pid) · \($0.commandSummary)" }
            .joined(separator: "\n")
    }

    public var ownershipDescription: String {
        listeners.allSatisfy(\.isOwnedByCurrentUser) ? "Owned by you" : "Mixed ownership"
    }

    public var canTerminate: Bool {
        TerminationPolicy().decision(for: self).isAllowed
    }

    public var terminationHelpText: String {
        switch TerminationPolicy().decision(for: self) {
        case .allowed:
            return "Review details before stopping this process."
        case .denied(let reason):
            return reason
        }
    }

    public var detailSummary: String {
        let parts = [
            pidSummary,
            processCount == 1 ? ownershipDescription : nil
        ].compactMap { $0 }

        return parts.joined(separator: " · ")
    }

    public var helpText: String {
        [
            "Endpoint: \(rawEndpointDescription)",
            "Process: \(pidSummary)",
            "Owner: \(ownershipDescription)",
            "Reason: \(detectionResult.primaryExplanation)",
            projectDirectorySummary.map { "Project: \($0)" },
            environmentVariableSummary.map { "Environment: \($0)" },
            primary.launchDateDescription.map { "Started: \($0)" },
            primary.executablePath.map { "Path: \($0)" },
            primary.commandSummary.map { "Command: \($0)" }
        ]
        .compactMap { $0 }
        .joined(separator: "\n")
    }

    public var category: PortListenerCategory {
        category(configuration: .default)
    }

    public func category(configuration: ProcessDetectionConfiguration) -> PortListenerCategory {
        if detectionResult(configuration: configuration).isAttentionWorthy, !isSystemService {
            return .developer
        }

        if isSystemService {
            return .system
        }

        return .application
    }

    public var detectionResult: ProcessDetectionResult {
        ProcessDetector().detect(primary.detectionContext)
    }

    public func detectionResult(configuration: ProcessDetectionConfiguration) -> ProcessDetectionResult {
        ProcessDetector(configuration: configuration).detect(primary.detectionContext)
    }

    public var environmentVariableSummary: String? {
        guard !primary.environmentVariableNames.isEmpty else {
            return nil
        }

        return primary.environmentVariableNames.joined(separator: ", ")
    }

    public var projectDirectorySummary: String? {
        let projects = listeners
            .compactMap(\.projectDirectory)
            .uniqued(by: \.path)
            .sorted { $0.displayPath.localizedCaseInsensitiveCompare($1.displayPath) == .orderedAscending }

        guard !projects.isEmpty else {
            return nil
        }

        return projects.map(\.displayPath).joined(separator: ", ")
    }

    public var isDeveloperRelevant: Bool {
        detectionResult.isAttentionWorthy
    }

    public func isDeveloperRelevant(configuration: ProcessDetectionConfiguration) -> Bool {
        detectionResult(configuration: configuration).isAttentionWorthy
    }

    public var isSystemService: Bool {
        guard let executablePath = primary.executablePath else {
            return false
        }

        return executablePath.hasPrefix("/System/Library/")
            || executablePath.hasPrefix("/usr/libexec/")
            || executablePath.hasPrefix("/usr/sbin/")
    }

    public var statusDescription: String {
        statusDescription(configuration: .default)
    }

    public func statusDescription(configuration: ProcessDetectionConfiguration) -> String {
        switch category(configuration: configuration) {
        case .developer:
            return detectionResult(configuration: configuration).primaryExplanation
        case .application:
            return processCount > 1 ? "\(processCount) related processes" : "Application service"
        case .system:
            return processCount > 1 ? "\(processCount) system processes" : "System service"
        }
    }

    public static func groups(from listeners: [PortListener]) -> [PortListenerGroup] {
        Dictionary(grouping: listeners, by: \.groupingKey)
            .values
            .map(PortListenerGroup.init(listeners:))
            .sorted { lhs, rhs in
                if lhs.primary.port == rhs.primary.port {
                    return lhs.commandName.localizedCaseInsensitiveCompare(rhs.commandName) == .orderedAscending
                }

                return lhs.primary.port < rhs.primary.port
            }
    }
}

public enum PortListenerCategory: Sendable {
    case developer
    case application
    case system
}
