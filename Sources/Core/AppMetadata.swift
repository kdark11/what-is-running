import Foundation

public struct AppMetadata: Equatable, Sendable {
    public let displayName: String
    public let version: String
    public let statusSummary: String

    public init(
        displayName: String = "What Is Running",
        version: String = "0.1.0",
        statusSummary: String = "Monitoring foundation is ready."
    ) {
        self.displayName = displayName
        self.version = version
        self.statusSummary = statusSummary
    }
}
