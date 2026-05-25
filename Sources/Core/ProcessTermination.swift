import Darwin
import Foundation
import OSLog

public enum ProcessSignal: Equatable, Sendable {
    case interrupt
    case terminate
    case kill

    var rawValue: Int32 {
        switch self {
        case .interrupt:
            return SIGINT
        case .terminate:
            return SIGTERM
        case .kill:
            return SIGKILL
        }
    }

    public var displayName: String {
        switch self {
        case .interrupt:
            return "SIGINT"
        case .terminate:
            return "SIGTERM"
        case .kill:
            return "SIGKILL"
        }
    }
}

public enum TerminationPolicyDecision: Equatable, Sendable {
    case allowed
    case denied(String)

    public var isAllowed: Bool {
        self == .allowed
    }
}

public struct TerminationPolicy: Sendable {
    public init() {}

    public func decision(for group: PortListenerGroup) -> TerminationPolicyDecision {
        guard !group.listeners.isEmpty else {
            return .denied("There are no processes to terminate.")
        }

        guard group.listeners.allSatisfy(\.isOwnedByCurrentUser) else {
            return .denied("What Is Running can only stop processes owned by the current user.")
        }

        return .allowed
    }

    public func decision(for process: ObservedProcess) -> TerminationPolicyDecision {
        guard process.isOwnedByCurrentUser else {
            return .denied("What Is Running can only stop processes owned by the current user.")
        }

        return .allowed
    }
}

public protocol ProcessTerminating: Sendable {
    func send(_ signal: ProcessSignal, to pid: Int32) async throws
}

public struct SystemProcessTerminator: ProcessTerminating {
    private let logger = Logger(subsystem: "WhatIsRunning", category: "ProcessTerminator")

    public init() {}

    public func send(_ signal: ProcessSignal, to pid: Int32) async throws {
        try await Task.detached(priority: .userInitiated) {
            let result = Darwin.kill(pid, signal.rawValue)
            guard result == 0 else {
                let errnoValue = errno
                throw ProcessTerminationError.signalFailed(
                    pid: pid,
                    signal: signal,
                    message: String(cString: strerror(errnoValue))
                )
            }
        }.value

        logger.info("Sent \(signal.displayName, privacy: .public) to PID \(pid)")
    }
}

public struct ProcessTerminationRequest: Equatable, Sendable {
    public let targetPIDs: [Int32]
    public let signal: ProcessSignal
    public let denialReason: String?

    public init(group: PortListenerGroup, signal: ProcessSignal) {
        self.targetPIDs = Set(group.listeners.map(\.pid)).sorted()
        self.signal = signal
        switch TerminationPolicy().decision(for: group) {
        case .allowed:
            self.denialReason = nil
        case .denied(let reason):
            self.denialReason = reason
        }
    }

    public init(process: ObservedProcess, signal: ProcessSignal) {
        self.targetPIDs = [process.pid]
        self.signal = signal
        switch TerminationPolicy().decision(for: process) {
        case .allowed:
            self.denialReason = nil
        case .denied(let reason):
            self.denialReason = reason
        }
    }

    public init(pid: Int32, isOwnedByCurrentUser: Bool, signal: ProcessSignal) {
        self.targetPIDs = [pid]
        self.signal = signal
        self.denialReason = isOwnedByCurrentUser
            ? nil
            : "What Is Running can only stop processes owned by the current user."
    }

    public init(processGroup: ObservedProcessGroup, signal: ProcessSignal) {
        self.targetPIDs = processGroup.processes.map(\.pid).sorted()
        self.signal = signal
        self.denialReason = processGroup.canTerminate ? nil : "What Is Running can only stop processes owned by the current user."
    }
}

public enum ProcessTerminationError: Error, Equatable, LocalizedError {
    case denied(String)
    case signalFailed(pid: Int32, signal: ProcessSignal, message: String)

    public var errorDescription: String? {
        switch self {
        case .denied(let message):
            return message
        case .signalFailed(let pid, let signal, let message):
            return "Failed to send \(signal.displayName) to PID \(pid): \(message)"
        }
    }
}

public struct ProcessTerminationService: Sendable {
    private let terminator: ProcessTerminating
    private let policy: TerminationPolicy

    public init(
        terminator: ProcessTerminating = SystemProcessTerminator(),
        policy: TerminationPolicy = TerminationPolicy()
    ) {
        self.terminator = terminator
        self.policy = policy
    }

    public func terminate(_ request: ProcessTerminationRequest) async throws {
        if let message = request.denialReason {
            throw ProcessTerminationError.denied(message)
        }

        for pid in request.targetPIDs {
            try await terminator.send(request.signal, to: pid)
        }
    }
}
