import Foundation
import WhatIsRunningCore

@main
struct WIRCommand {
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let command = arguments.first ?? "status"

        do {
            switch command {
            case "status":
                try await printStatus()
            case "watch":
                try await watch(arguments: Array(arguments.dropFirst()))
            case "stop":
                try await stop(arguments: Array(arguments.dropFirst()))
            case "help", "--help", "-h":
                printHelp()
            default:
                throw CLIError.invalidUsage("Unknown command: \(command)")
            }
        } catch {
            fputs("wir: \(error.localizedDescription)\n", stderr)
            print("")
            printHelp()
            Foundation.exit(1)
        }
    }

    private static func printStatus() async throws {
        let snapshot = try await ProcessSnapshotLoader().load()
        print(SnapshotRenderer(style: TerminalStyle()).render(snapshot))
    }

    private static func watch(arguments: [String]) async throws {
        let interval = try watchInterval(from: arguments)
        let loader = ProcessSnapshotLoader()
        let renderer = SnapshotRenderer(style: TerminalStyle())

        while true {
            let snapshot = try await loader.load()
            print(Terminal.clearScreen + renderer.render(snapshot), terminator: "\n")
            print(TerminalStyle().dim("\nWatching every \(Int(interval))s. Press Control-C to exit."), terminator: "\n")
            try await Task.sleep(for: .seconds(interval))
        }
    }

    private static func stop(arguments: [String]) async throws {
        guard let pidValue = arguments.first, let pid = Int32(pidValue) else {
            throw CLIError.invalidUsage("Usage: wir stop <PID> --signal term|kill|int")
        }

        let signal = try signal(from: arguments)
        let match = try await discoveredProcess(pid: pid)
        let request = ProcessTerminationRequest(
            pid: pid,
            isOwnedByCurrentUser: match.isOwnedByCurrentUser,
            signal: signal
        )

        try await ProcessTerminationService().terminate(request)
        print("Sent \(signal.displayName) to PID \(pid) (\(match.commandName)).")
    }

    private static func discoveredProcess(pid: Int32) async throws -> DiscoveredProcessMatch {
        async let listeners = ShellPortListenerDiscovery().discoverPortListeners()
        async let processes = ShellObservedProcessDiscovery().discoverObservedProcesses()

        let listenerMatches = try await listeners
            .filter { $0.pid == pid }
            .map {
                DiscoveredProcessMatch(
                    commandName: $0.commandName,
                    isOwnedByCurrentUser: $0.isOwnedByCurrentUser
                )
            }

        if let listenerMatch = listenerMatches.first {
            return listenerMatch
        }

        let processMatches = try await processes
            .filter { $0.pid == pid }
            .map {
                DiscoveredProcessMatch(
                    commandName: $0.commandName,
                    isOwnedByCurrentUser: $0.isOwnedByCurrentUser
                )
            }

        guard let processMatch = processMatches.first else {
            throw CLIError.processNotFound(pid)
        }

        return processMatch
    }

    private static func signal(from arguments: [String]) throws -> ProcessSignal {
        guard let signalFlagIndex = arguments.firstIndex(of: "--signal"),
              arguments.indices.contains(signalFlagIndex + 1)
        else {
            return .terminate
        }

        switch arguments[signalFlagIndex + 1].lowercased() {
        case "int", "interrupt", "sigint":
            return .interrupt
        case "term", "terminate", "sigterm":
            return .terminate
        case "kill", "sigkill":
            return .kill
        default:
            throw CLIError.invalidUsage("Signal must be one of: int, term, kill")
        }
    }

    private static func watchInterval(from arguments: [String]) throws -> TimeInterval {
        guard let intervalFlagIndex = arguments.firstIndex(of: "--interval") else {
            return 15
        }

        guard arguments.indices.contains(intervalFlagIndex + 1),
              let interval = TimeInterval(arguments[intervalFlagIndex + 1]),
              interval >= 2
        else {
            throw CLIError.invalidUsage("Usage: wir watch --interval 15")
        }

        return interval
    }

    private static func printHelp() {
        print("""
        What Is Running terminal companion

        Usage:
          wir status
              Print a remote-friendly snapshot of flagged activity and local listeners.

          wir watch [--interval 15]
              Refresh the terminal dashboard until you press Control-C.

          wir stop <PID> [--signal term|kill|int]
              Send an explicit signal to a discovered current-user process.
              Use kill only after term fails.

        Environment:
          OPENROUTER_MANAGEMENT_API_KEY enables full local-only OpenRouter spend visibility.
          OPENROUTER_API_KEY enables limited current-key usage visibility.
          NO_COLOR disables ANSI color output.
        """)
    }
}

private struct DiscoveredProcessMatch {
    let commandName: String
    let isOwnedByCurrentUser: Bool
}

private enum CLIError: LocalizedError {
    case invalidUsage(String)
    case processNotFound(Int32)

    var errorDescription: String? {
        switch self {
        case .invalidUsage(let message):
            return message
        case .processNotFound(let pid):
            return "PID \(pid) is not a discovered listener or flagged agent/model-connected process."
        }
    }
}
