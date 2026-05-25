import Foundation

public enum CommandOutputParser {
    public static func parseLsofListeners(_ output: String) -> [LsofListenerRecord] {
        output
            .split(whereSeparator: \.isNewline)
            .dropFirst()
            .compactMap { parseLsofLine(String($0)) }
    }

    public static func parseProcessMetadata(_ output: String) -> [Int32: ProcessMetadata] {
        output
            .split(whereSeparator: \.isNewline)
            .compactMap { parseProcessLine(String($0)) }
            .reduce(into: [:]) { metadataByPID, metadata in
                metadataByPID[metadata.pid] = metadata
            }
    }

    public static func parseProcessTree(_ output: String) -> [ProcessTreeRecord] {
        output
            .split(whereSeparator: \.isNewline)
            .compactMap { parseProcessTreeLine(String($0)) }
    }

    public static func parseObservedProcessRecords(_ output: String) -> [ObservedProcessRecord] {
        output
            .split(whereSeparator: \.isNewline)
            .compactMap { parseObservedProcessLine(String($0)) }
    }

    private static func parseLsofLine(_ line: String) -> LsofListenerRecord? {
        let fields = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard fields.count >= 9,
              let pid = Int32(fields[1]),
              let tcpIndex = fields.firstIndex(of: "TCP"),
              fields.indices.contains(tcpIndex + 1),
              let endpoint = parseTCPEndpoint(fields[tcpIndex + 1]) else {
            return nil
        }

        return LsofListenerRecord(
            commandName: decodeEscapedSpaces(fields[0]),
            pid: pid,
            user: fields[2],
            address: endpoint.address,
            port: endpoint.port,
            protocolName: endpoint.protocolName
        )
    }

    private static func parseProcessLine(_ line: String) -> ProcessMetadata? {
        let trimmedLine = line.trimmingCharacters(in: .whitespaces)
        let fields = trimmedLine.split(maxSplits: 7, whereSeparator: \.isWhitespace).map(String.init)
        guard fields.count == 8,
              let pid = Int32(fields[0]) else {
            return nil
        }

        let launchDateDescription = fields[2...6].joined(separator: " ")

        return ProcessMetadata(
            pid: pid,
            user: fields[1],
            launchDateDescription: launchDateDescription,
            command: fields[7].trimmingCharacters(in: .whitespaces)
        )
    }

    private static func parseProcessTreeLine(_ line: String) -> ProcessTreeRecord? {
        let trimmedLine = line.trimmingCharacters(in: .whitespaces)
        let fields = trimmedLine.split(maxSplits: 3, whereSeparator: \.isWhitespace).map(String.init)
        guard fields.count == 4,
              let pid = Int32(fields[0]),
              let parentPID = Int32(fields[1]) else {
            return nil
        }

        return ProcessTreeRecord(
            pid: pid,
            parentPID: parentPID,
            user: fields[2],
            command: fields[3].trimmingCharacters(in: .whitespaces)
        )
    }

    private static func parseObservedProcessLine(_ line: String) -> ObservedProcessRecord? {
        let trimmedLine = line.trimmingCharacters(in: .whitespaces)
        let fields = trimmedLine.split(maxSplits: 8, whereSeparator: \.isWhitespace).map(String.init)
        guard fields.count == 9,
              let pid = Int32(fields[0]),
              let parentPID = Int32(fields[1]) else {
            return nil
        }

        return ObservedProcessRecord(
            pid: pid,
            parentPID: parentPID,
            user: fields[2],
            launchDateDescription: fields[3...7].joined(separator: " "),
            command: fields[8].trimmingCharacters(in: .whitespaces)
        )
    }

    private static func parseTCPEndpoint(_ value: String) -> (protocolName: String, address: String, port: Int)? {
        let endpoint = value
        guard let separatorIndex = endpoint.lastIndex(of: ":"),
              let port = Int(endpoint[endpoint.index(after: separatorIndex)...]) else {
            return nil
        }

        let rawAddress = String(endpoint[..<separatorIndex])
        let normalizedAddress: String
        switch rawAddress {
        case "*":
            normalizedAddress = "0.0.0.0"
        case "[::1]":
            normalizedAddress = "::1"
        case "[::]":
            normalizedAddress = "::"
        default:
            normalizedAddress = rawAddress
        }

        return ("TCP", normalizedAddress, port)
    }

    private static func decodeEscapedSpaces(_ value: String) -> String {
        value.replacingOccurrences(of: "\\x20", with: " ")
    }
}

public struct LsofListenerRecord: Equatable, Sendable {
    public let commandName: String
    public let pid: Int32
    public let user: String
    public let address: String
    public let port: Int
    public let protocolName: String

    public init(
        commandName: String,
        pid: Int32,
        user: String,
        address: String,
        port: Int,
        protocolName: String
    ) {
        self.commandName = commandName
        self.pid = pid
        self.user = user
        self.address = address
        self.port = port
        self.protocolName = protocolName
    }
}
