import Testing

@testable import WhatIsRunningCore

@Suite("CommandOutputParser")
struct CommandOutputParserTests {
    @Test("Parses lsof TCP listener rows")
    func parsesLsofListeners() {
        let output = """
        COMMAND     PID      USER   FD   TYPE             DEVICE SIZE/OFF NODE NAME
        Python    10363 developer    6u  IPv4 0x2289fbf7e13acac0      0t0  TCP 127.0.0.1:5001 (LISTEN)
        Code\\x20H 78498 developer   20u  IPv4 0x4f8f75f090c55d85      0t0  TCP 127.0.0.1:57151 (LISTEN)
        rapportd   1063 developer   11u  IPv4 0x60d02f2378ffdbcc      0t0  TCP *:56415 (LISTEN)
        """

        let records = CommandOutputParser.parseLsofListeners(output)

        #expect(records.count == 3)
        #expect(records.first?.commandName == "Python")
        #expect(records.first?.pid == 10363)
        #expect(records.first?.address == "127.0.0.1")
        #expect(records.first?.port == 5001)
        #expect(records.dropFirst().first?.commandName == "Code H")
        #expect(records.last?.address == "0.0.0.0")
    }

    @Test("Parses ps process metadata")
    func parsesProcessMetadata() {
        let output = """
            10363 developer        Tue May 19 19:29:57 2026     /opt/homebrew/bin/python main.py
            83727 developer        Mon May 18 21:43:57 2026     /Applications/Codex.app/Contents/Resources/codex app-server --listen stdio://
        """

        let metadata = CommandOutputParser.parseProcessMetadata(output)

        #expect(metadata[10363]?.user == "developer")
        #expect(metadata[10363]?.launchDateDescription == "Tue May 19 19:29:57 2026")
        #expect(metadata[10363]?.command == "/opt/homebrew/bin/python main.py")
        #expect(metadata[83727]?.executablePath == "/Applications/Codex.app/Contents/Resources/codex")
    }

    @Test("Parses process tree rows")
    func parsesProcessTree() {
        let output = """
            10363     501 developer /opt/homebrew/bin/python app.py
            10364   10363 developer /opt/homebrew/bin/python worker.py OPENAI_API_KEY=secret
        """

        let records = CommandOutputParser.parseProcessTree(output)

        #expect(records.count == 2)
        #expect(records.first?.pid == 10363)
        #expect(records.first?.parentPID == 501)
        #expect(records.last?.parentPID == 10363)
        #expect(records.last?.command == "/opt/homebrew/bin/python worker.py OPENAI_API_KEY=secret")
    }

    @Test("Parses observed process rows with parent IDs and launch dates")
    func parsesObservedProcesses() {
        let output = """
            12345   501 developer        Wed May 20 19:29:57 2026     /opt/homebrew/bin/codex --model gpt-test
        """

        let records = CommandOutputParser.parseObservedProcessRecords(output)

        #expect(records.count == 1)
        #expect(records.first?.pid == 12345)
        #expect(records.first?.parentPID == 501)
        #expect(records.first?.launchDateDescription == "Wed May 20 19:29:57 2026")
        #expect(records.first?.commandName == "codex")
    }
}
