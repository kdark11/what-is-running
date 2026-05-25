import Testing

@testable import WhatIsRunningCore

@Suite("Project directory inference")
struct ProjectDirectoryTests {
    @Test("Infers project directory from command path under common container")
    func infersCommonContainerProjectPath() {
        let inference = ProjectDirectoryInference(currentUserHomeDirectory: "/Users/developer")

        let project = inference.infer(
            commandSummary: "/opt/homebrew/bin/python /Users/developer/dev/agent-app/server.py",
            executablePath: "/opt/homebrew/bin/python"
        )

        #expect(project?.path == "/Users/developer/dev/agent-app")
        #expect(project?.displayPath == "~/dev/agent-app")
        #expect(project?.name == "agent-app")
    }

    @Test("Ignores toolchain executable paths")
    func ignoresToolchainPaths() {
        let inference = ProjectDirectoryInference(currentUserHomeDirectory: "/Users/developer")

        let project = inference.infer(
            commandSummary: "/opt/homebrew/bin/python -m uvicorn app:server",
            executablePath: "/opt/homebrew/bin/python"
        )

        #expect(project == nil)
    }

    @Test("Does not infer paths outside the current user's home")
    func ignoresOtherUserPaths() {
        let inference = ProjectDirectoryInference(currentUserHomeDirectory: "/Users/developer")

        let project = inference.infer(
            commandSummary: "/Users/another/dev/app/server.py",
            executablePath: nil
        )

        #expect(project == nil)
    }
}
