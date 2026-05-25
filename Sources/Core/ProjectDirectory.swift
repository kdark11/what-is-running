import Foundation

public struct ProjectDirectory: Equatable, Sendable {
    public let path: String
    public let displayPath: String
    public let name: String

    public init(path: String, currentUserHomeDirectory: String? = nil) {
        self.path = path
        if let currentUserHomeDirectory,
           path == currentUserHomeDirectory || path.hasPrefix(currentUserHomeDirectory + "/") {
            self.displayPath = "~" + path.dropFirst(currentUserHomeDirectory.count)
        } else {
            self.displayPath = path
        }

        self.name = URL(fileURLWithPath: path).lastPathComponent
    }
}

public struct ProjectDirectoryInference: Sendable {
    private let currentUserHomeDirectory: String?
    private let projectContainerNames: Set<String>
    private let ignoredPathPrefixes: [String]

    public init(
        currentUserHomeDirectory: String? = nil,
        projectContainerNames: Set<String> = [
            "Developer",
            "Documents",
            "Projects",
            "Source",
            "code",
            "dev",
            "src",
            "work",
            "workspace",
            "repos"
        ],
        ignoredPathPrefixes: [String] = [
            "/Applications/",
            "/Library/",
            "/System/",
            "/bin/",
            "/opt/homebrew/",
            "/usr/"
        ]
    ) {
        self.currentUserHomeDirectory = currentUserHomeDirectory
        self.projectContainerNames = projectContainerNames
        self.ignoredPathPrefixes = ignoredPathPrefixes
    }

    public func infer(commandSummary: String?, executablePath: String?) -> ProjectDirectory? {
        let candidates = [
            commandSummary.map(pathCandidates),
            executablePath.map { [$0] }
        ]
        .compactMap { $0 }
        .flatMap { $0 }

        guard let projectPath = candidates.compactMap(projectPath).first else {
            return nil
        }

        return ProjectDirectory(path: projectPath, currentUserHomeDirectory: currentUserHomeDirectory)
    }

    private func pathCandidates(from commandSummary: String) -> [String] {
        commandSummary
            .split(whereSeparator: \.isWhitespace)
            .map { token in
                token.trimmingCharacters(in: CharacterSet(charactersIn: "\"',;()[]{}"))
            }
            .filter { $0.hasPrefix("/") }
    }

    private func projectPath(from path: String) -> String? {
        guard !ignoredPathPrefixes.contains(where: { path.hasPrefix($0) }) else {
            return nil
        }

        guard let currentUserHomeDirectory,
              path == currentUserHomeDirectory || path.hasPrefix(currentUserHomeDirectory + "/")
        else {
            return nil
        }

        let relativePath = String(path.dropFirst(currentUserHomeDirectory.count))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let components = relativePath.split(separator: "/").map(String.init)

        guard !components.isEmpty else {
            return nil
        }

        let projectRelativeComponents: [String]
        if components.count >= 2, projectContainerNames.contains(components[0]) {
            projectRelativeComponents = Array(components.prefix(2))
        } else {
            projectRelativeComponents = [components[0]]
        }

        return ([currentUserHomeDirectory] + projectRelativeComponents).joined(separator: "/")
    }
}
