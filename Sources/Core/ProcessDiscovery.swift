import Foundation
import OSLog

public protocol PortListenerDiscovering: Sendable {
    func discoverPortListeners() async throws -> [PortListener]
}

public protocol ObservedProcessDiscovering: Sendable {
    func discoverObservedProcesses() async throws -> [ObservedProcess]
}

public protocol CommandRunning: Sendable {
    func run(_ executablePath: String, arguments: [String]) async throws -> String
}

public struct ShellCommandRunner: CommandRunning {
    public init() {}

    public func run(_ executablePath: String, arguments: [String]) async throws -> String {
        try await Task.detached(priority: .utility) {
            let logger = Logger(subsystem: "WhatIsRunning", category: "CommandRunner")
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executablePath)
            process.arguments = arguments

            let outputPipe = Pipe()
            let errorPipe = Pipe()
            process.standardOutput = outputPipe
            process.standardError = errorPipe

            logger.info("Running command: \(executablePath, privacy: .public) \(arguments.joined(separator: " "), privacy: .public)")

            try process.run()

            async let output = Self.readAllData(from: outputPipe)
            async let errorOutput = Self.readAllData(from: errorPipe)
            process.waitUntilExit()
            let (standardOutput, standardError) = await (output, errorOutput)

            guard process.terminationStatus == 0 else {
                let message = String(data: standardError, encoding: .utf8) ?? "Command failed."
                logger.error("Command failed: \(executablePath, privacy: .public), status: \(process.terminationStatus), stderr bytes: \(standardError.count)")
                throw ProcessDiscoveryError.commandFailed(message.trimmingCharacters(in: .whitespacesAndNewlines))
            }

            logger.info("Command succeeded: \(executablePath, privacy: .public), stdout bytes: \(standardOutput.count)")
            return String(data: standardOutput, encoding: .utf8) ?? ""
        }.value
    }

    private static func readAllData(from pipe: Pipe) async -> Data {
        await Task.detached(priority: .utility) {
            pipe.fileHandleForReading.readDataToEndOfFile()
        }.value
    }
}

public struct ShellPortListenerDiscovery: PortListenerDiscovering {
    private let logger = Logger(subsystem: "WhatIsRunning", category: "ProcessDiscovery")
    private let commandRunner: CommandRunning
    private let redactor: Redactor
    private let environmentVariableNameExtractor: EnvironmentVariableNameExtractor
    private let projectDirectoryInference: ProjectDirectoryInference
    private let currentUser: String

    public init(
        commandRunner: CommandRunning = ShellCommandRunner(),
        redactor: Redactor = Redactor(),
        environmentVariableNameExtractor: EnvironmentVariableNameExtractor = EnvironmentVariableNameExtractor(),
        projectDirectoryInference: ProjectDirectoryInference = ProjectDirectoryInference(
            currentUserHomeDirectory: NSHomeDirectory()
        ),
        currentUser: String = NSUserName()
    ) {
        self.commandRunner = commandRunner
        self.redactor = redactor
        self.environmentVariableNameExtractor = environmentVariableNameExtractor
        self.projectDirectoryInference = projectDirectoryInference
        self.currentUser = currentUser
    }

    public func discoverPortListeners() async throws -> [PortListener] {
        logger.info("Starting local TCP listener discovery")

        let lsofOutput = try await commandRunner.run("/usr/sbin/lsof", arguments: ["-nP", "-iTCP", "-sTCP:LISTEN"])
        let listenerRecords = CommandOutputParser.parseLsofListeners(lsofOutput)
        logger.info("Parsed \(listenerRecords.count) listener record(s) from lsof")

        let processMetadata: [Int32: ProcessMetadata]
        do {
            let psOutput = try await commandRunner.run("/bin/ps", arguments: ["-axo", "pid=,user=,lstart=,command="])
            processMetadata = CommandOutputParser.parseProcessMetadata(psOutput)
            logger.info("Parsed \(processMetadata.count) process metadata record(s) from ps")
        } catch {
            processMetadata = [:]
            logger.warning("Process metadata lookup failed; continuing with lsof data only: \(error.localizedDescription, privacy: .public)")
        }

        let childProcessesByParentPID: [Int32: [ChildProcess]]
        do {
            let treeOutput = try await commandRunner.run("/bin/ps", arguments: ["-axo", "pid=,ppid=,user=,command="])
            let processTree = CommandOutputParser.parseProcessTree(treeOutput)
            childProcessesByParentPID = Self.childProcessesByParentPID(
                from: processTree,
                redactor: redactor
            )
            logger.info("Parsed \(processTree.count) process tree record(s) from ps")
        } catch {
            childProcessesByParentPID = [:]
            logger.warning("Process tree lookup failed; continuing without child process data: \(error.localizedDescription, privacy: .public)")
        }

        var seenListenerIDs = Set<String>()
        let listeners = listenerRecords
            .filter { isRelevantLocalAddress($0.address) }
            .map { record in
                let metadata = processMetadata[record.pid]
                let commandSummary = metadata.map { redactor.redactCommandSummary($0.command) }
                let executablePath = metadata?.executablePath
                let launchDateDescription = metadata?.launchDateDescription
                let commandName = metadata?.commandName ?? record.commandName
                return PortListener(
                    commandName: commandName,
                    pid: record.pid,
                    user: metadata?.user ?? record.user,
                    address: record.address,
                    port: record.port,
                    protocolName: record.protocolName,
                    executablePath: executablePath,
                    launchDateDescription: launchDateDescription,
                    commandSummary: commandSummary,
                    isOwnedByCurrentUser: (metadata?.user ?? record.user) == currentUser,
                    childProcesses: childProcessesByParentPID[record.pid] ?? [],
                    environmentVariableNames: metadata.map {
                        environmentVariableNameExtractor.extractRelevantNames(from: $0.command)
                    } ?? [],
                    processIdentity: ProcessIdentity(
                        pid: record.pid,
                        launchDateDescription: launchDateDescription,
                        executablePath: executablePath,
                        commandSummary: commandSummary,
                        commandName: commandName
                    ),
                    projectDirectory: projectDirectoryInference.infer(
                        commandSummary: commandSummary,
                        executablePath: executablePath
                    )
                )
            }
            .filter { listener in
                seenListenerIDs.insert(listener.id).inserted
            }
            .sorted { lhs, rhs in
                if lhs.port == rhs.port {
                    return lhs.pid < rhs.pid
                }

                return lhs.port < rhs.port
            }

        logger.info("Discovery finished with \(listeners.count) deduplicated relevant local listener(s)")
        return listeners
    }

    private func isRelevantLocalAddress(_ address: String) -> Bool {
        LocalPortAddress.isRelevant(address)
    }

    private static func childProcessesByParentPID(
        from processTree: [ProcessTreeRecord],
        redactor: Redactor
    ) -> [Int32: [ChildProcess]] {
        let childrenByParent = Dictionary(grouping: processTree, by: \.parentPID)

        func descendants(of parentPID: Int32, seen: Set<Int32> = []) -> [ChildProcess] {
            let directChildren = childrenByParent[parentPID, default: []]
                .filter { !seen.contains($0.pid) }
                .sorted { $0.pid < $1.pid }

            return directChildren.flatMap { child -> [ChildProcess] in
                let childProcess = ChildProcess(
                    pid: child.pid,
                    parentPID: child.parentPID,
                    user: child.user,
                    commandSummary: redactor.redactCommandSummary(child.command)
                )

                return [childProcess] + descendants(of: child.pid, seen: seen.union([child.pid]))
            }
        }

        return processTree.reduce(into: [:]) { result, record in
            let childProcesses = descendants(of: record.pid)
            if !childProcesses.isEmpty {
                result[record.pid] = childProcesses
            }
        }
    }
}

public struct ShellObservedProcessDiscovery: ObservedProcessDiscovering {
    private let logger = Logger(subsystem: "WhatIsRunning", category: "ObservedProcessDiscovery")
    private let commandRunner: CommandRunning
    private let redactor: Redactor
    private let environmentVariableNameExtractor: EnvironmentVariableNameExtractor
    private let projectDirectoryInference: ProjectDirectoryInference
    private let currentUser: String

    public init(
        commandRunner: CommandRunning = ShellCommandRunner(),
        redactor: Redactor = Redactor(),
        environmentVariableNameExtractor: EnvironmentVariableNameExtractor = EnvironmentVariableNameExtractor(),
        projectDirectoryInference: ProjectDirectoryInference = ProjectDirectoryInference(
            currentUserHomeDirectory: NSHomeDirectory()
        ),
        currentUser: String = NSUserName()
    ) {
        self.commandRunner = commandRunner
        self.redactor = redactor
        self.environmentVariableNameExtractor = environmentVariableNameExtractor
        self.projectDirectoryInference = projectDirectoryInference
        self.currentUser = currentUser
    }

    public func discoverObservedProcesses() async throws -> [ObservedProcess] {
        logger.info("Starting observed process discovery")

        let psOutput = try await commandRunner.run("/bin/ps", arguments: ["-axo", "pid=,ppid=,user=,lstart=,command="])
        let records = CommandOutputParser.parseObservedProcessRecords(psOutput)
        let recordsByPID = records.reduce(into: [Int32: ObservedProcessRecord]()) { result, record in
            result[record.pid] = record
        }
        let processes = records
            .map { makeObservedProcess(from: $0, recordsByPID: recordsByPID) }
            .filter { $0.detectionResult.isAttentionWorthy }
            .sorted { lhs, rhs in
                if lhs.commandName == rhs.commandName {
                    return lhs.pid < rhs.pid
                }

                return lhs.commandName.localizedCaseInsensitiveCompare(rhs.commandName) == .orderedAscending
            }

        logger.info("Observed process discovery found \(processes.count) flagged process(es)")
        return processes
    }

    private func makeObservedProcess(
        from record: ObservedProcessRecord,
        recordsByPID: [Int32: ObservedProcessRecord]
    ) -> ObservedProcess {
        let commandSummary = redactor.redactCommandSummary(record.command)
        return ObservedProcess(
            pid: record.pid,
            parentPID: record.parentPID,
            user: record.user,
            commandName: record.commandName,
            executablePath: record.executablePath,
            launchDateDescription: record.launchDateDescription,
            commandSummary: commandSummary,
            isOwnedByCurrentUser: record.user == currentUser,
            environmentVariableNames: environmentVariableNameExtractor.extractRelevantNames(from: record.command),
            processIdentity: ProcessIdentity(
                pid: record.pid,
                launchDateDescription: record.launchDateDescription,
                executablePath: record.executablePath,
                commandSummary: commandSummary,
                commandName: record.commandName
            ),
            activityRootPID: Self.activityRootPID(for: record, recordsByPID: recordsByPID),
            projectDirectory: projectDirectoryInference.infer(
                commandSummary: commandSummary,
                executablePath: record.executablePath
            )
        )
    }

    private static func activityRootPID(
        for record: ObservedProcessRecord,
        recordsByPID: [Int32: ObservedProcessRecord]
    ) -> Int32 {
        var current = record
        var seen = Set<Int32>([record.pid])

        while let parent = recordsByPID[current.parentPID],
              parent.user == record.user,
              parent.pid > 1,
              seen.insert(parent.pid).inserted {
            current = parent
        }

        return current.pid
    }
}

public enum ProcessDiscoveryError: Error, Equatable, LocalizedError {
    case commandFailed(String)

    public var errorDescription: String? {
        switch self {
        case .commandFailed(let message):
            return message.isEmpty ? "Process discovery command failed." : message
        }
    }
}
