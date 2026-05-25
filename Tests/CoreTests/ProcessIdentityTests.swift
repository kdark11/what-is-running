import Testing

@testable import WhatIsRunningCore

@Suite("Process identity")
struct ProcessIdentityTests {
    @Test("Stable ID changes when launch time changes for reused PID")
    func stableIDChangesForPIDReuse() {
        let first = ProcessIdentity(
            pid: 1234,
            launchDateDescription: "Fri May 22 10:00:00 2026",
            executablePath: "/opt/homebrew/bin/codex",
            commandSummary: "/opt/homebrew/bin/codex",
            commandName: "codex"
        )
        let second = ProcessIdentity(
            pid: 1234,
            launchDateDescription: "Fri May 22 11:00:00 2026",
            executablePath: "/opt/homebrew/bin/codex",
            commandSummary: "/opt/homebrew/bin/codex",
            commandName: "codex"
        )

        #expect(first.stableID != second.stableID)
    }

    @Test("Stable ID changes when command fingerprint changes")
    func stableIDChangesForCommandChanges() {
        let first = ProcessIdentity(
            pid: 1234,
            launchDateDescription: "Fri May 22 10:00:00 2026",
            executablePath: "/opt/homebrew/bin/python",
            commandSummary: "/opt/homebrew/bin/python /Users/developer/dev/app/server.py",
            commandName: "python"
        )
        let second = ProcessIdentity(
            pid: 1234,
            launchDateDescription: "Fri May 22 10:00:00 2026",
            executablePath: "/opt/homebrew/bin/python",
            commandSummary: "/opt/homebrew/bin/python /Users/developer/dev/other/server.py",
            commandName: "python"
        )

        #expect(first.commandFingerprint != second.commandFingerprint)
        #expect(first.stableID != second.stableID)
    }
}
