import Testing

@testable import WhatIsRunningCore

@Suite("PortListenerGroup")
struct PortListenerGroupTests {
    @Test("Groups multiple processes for the same command and endpoint")
    func groupsMultipleProcessesForSameEndpoint() {
        let listeners = [
            PortListener(
                commandName: "Python",
                pid: 100,
                user: "developer",
                address: "127.0.0.1",
                port: 5001,
                executablePath: "/opt/python",
                commandSummary: "/opt/python main.py",
                isOwnedByCurrentUser: true
            ),
            PortListener(
                commandName: "Python",
                pid: 101,
                user: "developer",
                address: "127.0.0.1",
                port: 5001,
                executablePath: "/opt/python",
                commandSummary: "/opt/python main.py",
                isOwnedByCurrentUser: true
            )
        ]

        let groups = PortListenerGroup.groups(from: listeners)

        #expect(groups.count == 1)
        #expect(groups.first?.processCount == 2)
        #expect(groups.first?.pidSummary == "2 processes")
    }

    @Test("Keeps different endpoints separate")
    func keepsDifferentEndpointsSeparate() {
        let listeners = [
            PortListener(
                commandName: "ControlCe",
                pid: 1172,
                user: "developer",
                address: "0.0.0.0",
                port: 5000,
                commandSummary: "/System/ControlCenter",
                isOwnedByCurrentUser: true
            ),
            PortListener(
                commandName: "ControlCe",
                pid: 1172,
                user: "developer",
                address: "0.0.0.0",
                port: 7000,
                commandSummary: "/System/ControlCenter",
                isOwnedByCurrentUser: true
            )
        ]

        let groups = PortListenerGroup.groups(from: listeners)

        #expect(groups.count == 2)
    }

    @Test("Classifies developer services as attention-worthy")
    func classifiesDeveloperServices() {
        let group = PortListenerGroup(listeners: [
            PortListener(
                commandName: "Python",
                pid: 100,
                user: "developer",
                address: "127.0.0.1",
                port: 5001,
                executablePath: "/opt/homebrew/bin/python",
                commandSummary: "/opt/homebrew/bin/python main.py",
                isOwnedByCurrentUser: true
            )
        ])

        #expect(group.category == .developer)
        #expect(group.endpointDescription == "localhost:5001")
        #expect(group.statusDescription == "Command matches local development runtime")
    }

    @Test("Classifies macOS system services as background")
    func classifiesSystemServices() {
        let group = PortListenerGroup(listeners: [
            PortListener(
                commandName: "ControlCe",
                pid: 1172,
                user: "developer",
                address: "0.0.0.0",
                port: 5000,
                executablePath: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter",
                commandSummary: "/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter",
                isOwnedByCurrentUser: true
            )
        ])

        #expect(group.category == .system)
        #expect(group.endpointDescription == "all interfaces:5000")
    }

    @Test("Does not classify endpoint-only application listeners as developer services")
    func doesNotClassifyEndpointOnlyApplicationsAsDeveloperServices() {
        let group = PortListenerGroup(listeners: [
            PortListener(
                commandName: "Preview",
                pid: 200,
                user: "developer",
                address: "127.0.0.1",
                port: 6000,
                executablePath: "/Applications/Preview.app/Contents/MacOS/Preview",
                commandSummary: "/Applications/Preview.app/Contents/MacOS/Preview",
                isOwnedByCurrentUser: true
            )
        ])

        #expect(group.category == .application)
        #expect(group.detectionResult.explanations == ["Listening on localhost port 6000"])
    }
}
