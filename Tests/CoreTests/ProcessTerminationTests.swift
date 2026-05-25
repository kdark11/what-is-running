import Testing

@testable import WhatIsRunningCore

@Suite("Process termination")
struct ProcessTerminationTests {
    @Test("Allows terminating current-user listener groups")
    func allowsCurrentUserGroups() {
        let group = listenerGroup(isOwnedByCurrentUser: true)
        let decision = TerminationPolicy().decision(for: group)

        #expect(decision == .allowed)
    }

    @Test("Denies terminating listener groups with other owners")
    func deniesOtherUserGroups() {
        let group = listenerGroup(isOwnedByCurrentUser: false)
        let decision = TerminationPolicy().decision(for: group)

        #expect(decision == .denied("What Is Running can only stop processes owned by the current user."))
    }

    @Test("Sends requested signal to each unique PID")
    func sendsSignalToUniquePIDs() async throws {
        let terminator = RecordingTerminator()
        let service = ProcessTerminationService(terminator: terminator)
        let group = PortListenerGroup(listeners: [
            listener(pid: 101, port: 3000),
            listener(pid: 101, port: 3001),
            listener(pid: 102, port: 3000)
        ])

        try await service.terminate(ProcessTerminationRequest(group: group, signal: .interrupt))

        let calls = await terminator.calls
        #expect(calls == [
            RecordedSignal(signal: .interrupt, pid: 101),
            RecordedSignal(signal: .interrupt, pid: 102)
        ])
    }

    @Test("Does not send signals when policy denies the request")
    func doesNotSendDeniedSignals() async {
        let terminator = RecordingTerminator()
        let service = ProcessTerminationService(terminator: terminator)
        let group = listenerGroup(isOwnedByCurrentUser: false)

        do {
            try await service.terminate(ProcessTerminationRequest(group: group, signal: .kill))
        } catch ProcessTerminationError.denied {
        } catch {
            Issue.record("Expected policy denial, got \(error)")
        }

        let calls = await terminator.calls
        #expect(calls.isEmpty)
    }

    @Test("Allows direct PID termination only for current-user processes")
    func directPIDTerminationRespectsOwnership() {
        let allowed = ProcessTerminationRequest(pid: 100, isOwnedByCurrentUser: true, signal: .terminate)
        let denied = ProcessTerminationRequest(pid: 101, isOwnedByCurrentUser: false, signal: .terminate)

        #expect(allowed.denialReason == nil)
        #expect(denied.denialReason == "What Is Running can only stop processes owned by the current user.")
    }

    private func listenerGroup(isOwnedByCurrentUser: Bool) -> PortListenerGroup {
        PortListenerGroup(listeners: [
            listener(pid: 100, port: 3000, isOwnedByCurrentUser: isOwnedByCurrentUser)
        ])
    }

    private func listener(
        pid: Int32,
        port: Int,
        isOwnedByCurrentUser: Bool = true
    ) -> PortListener {
        PortListener(
            commandName: "node",
            pid: pid,
            user: isOwnedByCurrentUser ? "developer" : "root",
            address: "127.0.0.1",
            port: port,
            executablePath: "/opt/homebrew/bin/node",
            commandSummary: "/opt/homebrew/bin/node server.js",
            isOwnedByCurrentUser: isOwnedByCurrentUser
        )
    }
}

private struct RecordedSignal: Equatable, Sendable {
    let signal: ProcessSignal
    let pid: Int32
}

private actor RecordingTerminator: ProcessTerminating {
    private(set) var calls: [RecordedSignal] = []

    func send(_ signal: ProcessSignal, to pid: Int32) async throws {
        calls.append(RecordedSignal(signal: signal, pid: pid))
    }
}
