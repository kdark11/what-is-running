import Foundation
import Testing

@testable import WhatIsRunningCore

@Suite("ShellPortListenerDiscovery")
struct ProcessDiscoveryTests {
    @Test("Combines listener rows with process metadata")
    func combinesListenerRowsWithProcessMetadata() async throws {
        let discovery = ShellPortListenerDiscovery(
            commandRunner: StubCommandRunner(outputs: [
                "/usr/sbin/lsof": """
                COMMAND     PID      USER   FD   TYPE             DEVICE SIZE/OFF NODE NAME
                Python    10363 developer    6u  IPv4 0x2289fbf7e13acac0      0t0  TCP 127.0.0.1:5001 (LISTEN)
                Python    10363 developer    8u  IPv4 0x2289fbf7e13acac0      0t0  TCP 127.0.0.1:5001 (LISTEN)
                remote      999 root          6u  IPv4 0x2289fbf7e13acac1      0t0  TCP *:7001 (LISTEN)
                ignored     100 developer     6u  IPv4 0x2289fbf7e13acac2      0t0  TCP 192.168.1.10:8000 (LISTEN)
                """,
                "/bin/ps": """
                    10363 developer        Tue May 19 19:29:57 2026     /opt/homebrew/bin/python main.py OPENROUTER_API_KEY=secret
                      999 root             Tue May 19 19:30:00 2026     /usr/bin/remote-daemon
                    10363     501 developer /opt/homebrew/bin/python main.py OPENROUTER_API_KEY=secret
                    10364   10363 developer /opt/homebrew/bin/python worker.py OPENAI_API_KEY=secret
                    10365   10364 developer /opt/homebrew/bin/python nested.py
                """
            ]),
            projectDirectoryInference: ProjectDirectoryInference(currentUserHomeDirectory: "/Users/developer"),
            currentUser: "developer"
        )

        let listeners = try await discovery.discoverPortListeners()

        #expect(listeners.count == 2)
        #expect(listeners.first?.port == 5001)
        #expect(listeners.first?.executablePath == "/opt/homebrew/bin/python")
        #expect(listeners.first?.commandSummary == "/opt/homebrew/bin/python main.py OPENROUTER_API_KEY=<redacted>")
        #expect(listeners.first?.environmentVariableNames == ["OPENROUTER_API_KEY"])
        #expect(listeners.first?.childProcesses.count == 2)
        #expect(listeners.first?.childProcesses.first?.commandSummary == "/opt/homebrew/bin/python worker.py OPENAI_API_KEY=<redacted>")
        #expect(listeners.first?.isOwnedByCurrentUser == true)
        #expect(listeners.last?.port == 7001)
        #expect(listeners.last?.isOwnedByCurrentUser == false)
    }

    @Test("Infers project directories for listeners")
    func infersProjectDirectories() async throws {
        let discovery = ShellPortListenerDiscovery(
            commandRunner: StubCommandRunner(outputs: [
                "/usr/sbin/lsof": """
                COMMAND     PID      USER   FD   TYPE             DEVICE SIZE/OFF NODE NAME
                Python    10363 developer    6u  IPv4 0x2289fbf7e13acac0      0t0  TCP 127.0.0.1:5001 (LISTEN)
                """,
                "/bin/ps": """
                    10363 developer        Tue May 19 19:29:57 2026     /opt/homebrew/bin/python /Users/developer/dev/agent-app/main.py
                    10363     501 developer /opt/homebrew/bin/python /Users/developer/dev/agent-app/main.py
                """
            ]),
            projectDirectoryInference: ProjectDirectoryInference(currentUserHomeDirectory: "/Users/developer"),
            currentUser: "developer"
        )

        let listeners = try await discovery.discoverPortListeners()

        #expect(listeners.first?.projectDirectory?.displayPath == "~/dev/agent-app")
    }

    @Test("Falls back to lsof data when process metadata lookup fails")
    func fallsBackWhenProcessMetadataFails() async throws {
        let discovery = ShellPortListenerDiscovery(
            commandRunner: StubCommandRunner(
                outputs: [
                    "/usr/sbin/lsof": """
                    COMMAND     PID      USER   FD   TYPE             DEVICE SIZE/OFF NODE NAME
                    Python    10363 developer    6u  IPv4 0x2289fbf7e13acac0      0t0  TCP 127.0.0.1:5001 (LISTEN)
                    """
                ],
                failingCommands: ["/bin/ps"]
            ),
            currentUser: "developer"
        )

        let listeners = try await discovery.discoverPortListeners()

        #expect(listeners.count == 1)
        #expect(listeners.first?.commandName == "Python")
        #expect(listeners.first?.port == 5001)
        #expect(listeners.first?.commandSummary == nil)
    }
}

@Suite("ShellObservedProcessDiscovery")
struct ObservedProcessDiscoveryTests {
    @Test("Finds flagged process-only agent tools")
    func findsFlaggedProcesses() async throws {
        let discovery = ShellObservedProcessDiscovery(
            commandRunner: StubCommandRunner(outputs: [
                "/bin/ps": """
                    12345   501 developer        Wed May 20 19:29:57 2026     /opt/homebrew/bin/codex --model gpt-test
                    12346   501 developer        Wed May 20 19:30:00 2026     /Applications/Preview.app/Contents/MacOS/Preview
                """
            ]),
            projectDirectoryInference: ProjectDirectoryInference(currentUserHomeDirectory: "/Users/developer"),
            currentUser: "developer"
        )

        let processes = try await discovery.discoverObservedProcesses()

        #expect(processes.count == 1)
        #expect(processes.first?.commandName == "codex")
        #expect(processes.first?.pid == 12345)
        #expect(processes.first?.detectionResult.primaryExplanation == "Command name matches known agent tool")
    }

    @Test("Keeps only relevant environment variable names")
    func keepsEnvironmentVariableNames() async throws {
        let discovery = ShellObservedProcessDiscovery(
            commandRunner: StubCommandRunner(outputs: [
                "/bin/ps": """
                    12345   501 developer        Wed May 20 19:29:57 2026     OPENAI_API_KEY=secret /usr/local/bin/server
                """
            ]),
            currentUser: "developer"
        )

        let processes = try await discovery.discoverObservedProcesses()

        #expect(processes.first?.environmentVariableNames == ["OPENAI_API_KEY"])
        #expect(processes.first?.commandSummary == "OPENAI_API_KEY=<redacted> /usr/local/bin/server")
    }

    @Test("Groups related flagged process trees")
    func groupsRelatedProcesses() async throws {
        let discovery = ShellObservedProcessDiscovery(
            commandRunner: StubCommandRunner(outputs: [
                "/bin/ps": """
                    10000   501 developer        Wed May 20 19:29:57 2026     node /opt/homebrew/bin/codex
                    10001 10000 developer        Wed May 20 19:29:58 2026     /opt/homebrew/lib/node_modules/@openai/codex/vendor/codex
                    10002 10001 developer        Wed May 20 19:29:59 2026     ./Codex Computer Use.app/Contents/MacOS/SkyComputerUseClient mcp
                """
            ]),
            currentUser: "developer"
        )

        let processes = try await discovery.discoverObservedProcesses()
        let groups = ObservedProcessGroup.groups(from: processes)

        #expect(processes.count == 3)
        #expect(groups.count == 1)
        #expect(groups.first?.pidSummary == "3 related processes")
        #expect(groups.first?.commandName == "node")
    }

    @Test("Groups flagged children through unflagged current-user parents")
    func groupsThroughUnflaggedParents() async throws {
        let discovery = ShellObservedProcessDiscovery(
            commandRunner: StubCommandRunner(outputs: [
                "/bin/ps": """
                    10000   501 developer        Wed May 20 19:29:57 2026     /bin/zsh
                    10001 10000 developer        Wed May 20 19:29:58 2026     /opt/homebrew/bin/codex --model gpt-test
                    10002 10000 developer        Wed May 20 19:29:59 2026     /opt/homebrew/bin/claude --model claude-test
                """
            ]),
            currentUser: "developer"
        )

        let processes = try await discovery.discoverObservedProcesses()
        let groups = ObservedProcessGroup.groups(from: processes)

        #expect(processes.count == 2)
        #expect(groups.count == 1)
        #expect(groups.first?.pidSummary == "2 related processes")
    }
}

private struct StubCommandRunner: CommandRunning {
    let outputs: [String: String]
    var failingCommands: Set<String> = []

    func run(_ executablePath: String, arguments: [String]) async throws -> String {
        if failingCommands.contains(executablePath) {
            throw ProcessDiscoveryError.commandFailed("stub failure")
        }

        return outputs[executablePath] ?? ""
    }
}
