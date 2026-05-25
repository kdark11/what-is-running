import Foundation

public struct OpenRouterUsageConfiguration: Equatable, Sendable {
    public let apiKey: String?
    public let managementApiKey: String?
    public let baseURL: URL

    public init(
        apiKey: String?,
        managementApiKey: String? = nil,
        baseURL: URL = OpenRouterUsageConfiguration.defaultBaseURL
    ) {
        self.apiKey = apiKey?.nilIfBlank
        self.managementApiKey = managementApiKey?.nilIfBlank
        self.baseURL = baseURL
    }

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        self.init(environment: environment, envFileURL: Self.defaultEnvFileURL)
    }

    public init(environment: [String: String], envFileURL: URL?) {
        let envFileValues = envFileURL.flatMap { try? DotEnvFile.load(url: $0) } ?? [:]
        let values = envFileValues.merging(environment) { _, environmentValue in environmentValue }

        self.init(
            apiKey: values["OPENROUTER_API_KEY"],
            managementApiKey: values["OPENROUTER_MANAGEMENT_API_KEY"],
            baseURL: values["OPENROUTER_BASE_URL"].flatMap(URL.init(string:))
                ?? Self.defaultBaseURL
        )
    }

    public var isConfigured: Bool {
        apiKey != nil || managementApiKey != nil
    }

    var preferredKey: String? {
        managementApiKey ?? apiKey
    }

    public static let defaultBaseURL = URL(string: "https://openrouter.ai/api/v1")
        ?? URL(fileURLWithPath: "/")

    private static var defaultEnvFileURL: URL {
        URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appending(path: ".env")
    }
}

public struct OpenRouterUsageSnapshot: Equatable, Sendable {
    public let balanceRemaining: Decimal?
    public let limit: Decimal?
    public let limitRemaining: Decimal?
    public let spendLastHour: Decimal?
    public let spendLastDay: Decimal?
    public let spendLastWeek: Decimal?
    public let requestsLastDay: Int?
    public let requestsLastWeek: Int?
    public let refreshedAt: Date
    public let hourlySpendUnavailableReason: String?

    public init(
        balanceRemaining: Decimal?,
        limit: Decimal?,
        limitRemaining: Decimal?,
        spendLastHour: Decimal?,
        spendLastDay: Decimal?,
        spendLastWeek: Decimal?,
        requestsLastDay: Int?,
        requestsLastWeek: Int?,
        refreshedAt: Date,
        hourlySpendUnavailableReason: String?
    ) {
        self.balanceRemaining = balanceRemaining
        self.limit = limit
        self.limitRemaining = limitRemaining
        self.spendLastHour = spendLastHour
        self.spendLastDay = spendLastDay
        self.spendLastWeek = spendLastWeek
        self.requestsLastDay = requestsLastDay
        self.requestsLastWeek = requestsLastWeek
        self.refreshedAt = refreshedAt
        self.hourlySpendUnavailableReason = hourlySpendUnavailableReason
    }
}

public enum OpenRouterUsageError: LocalizedError, Equatable {
    case missingAPIKey
    case invalidResponseStatus(Int)
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Set OPENROUTER_MANAGEMENT_API_KEY to show full OpenRouter spend."
        case .invalidResponseStatus(let statusCode):
            return "OpenRouter returned HTTP \(statusCode)."
        case .transport(let message):
            return message
        }
    }
}

public protocol OpenRouterUsageFetching: Sendable {
    func fetchUsageSnapshot() async throws -> OpenRouterUsageSnapshot
}

public final class OpenRouterUsageClient: OpenRouterUsageFetching, Sendable {
    private let configuration: OpenRouterUsageConfiguration
    private let session: URLSession
    private let decoder: JSONDecoder

    public init(
        configuration: OpenRouterUsageConfiguration = OpenRouterUsageConfiguration(),
        session: URLSession = .shared
    ) {
        self.configuration = configuration
        self.session = session
        self.decoder = JSONDecoder()
    }

    public func fetchUsageSnapshot() async throws -> OpenRouterUsageSnapshot {
        guard let apiKey = configuration.preferredKey else {
            throw OpenRouterUsageError.missingAPIKey
        }

        do {
            if configuration.managementApiKey != nil {
                return try await fetchManagementKeyUsageSnapshot(apiKey: apiKey)
            }

            let key = try await fetchCurrentKey(apiKey: apiKey)
            if key.isManagementKey {
                return try await fetchManagementKeyUsageSnapshot(apiKey: apiKey)
            }

            return try await fetchCurrentKeyUsageSnapshot(apiKey: apiKey, key: key)
        } catch let error as OpenRouterUsageError {
            throw error
        } catch {
            throw OpenRouterUsageError.transport(error.localizedDescription)
        }
    }

    private func fetchCurrentKeyUsageSnapshot(apiKey: String, key: CurrentKey) async throws -> OpenRouterUsageSnapshot {
        return OpenRouterUsageSnapshot(
            balanceRemaining: nil,
            limit: key.limit,
            limitRemaining: key.limitRemaining,
            spendLastHour: nil,
            spendLastDay: key.usageDaily,
            spendLastWeek: key.usageWeekly,
            requestsLastDay: nil,
            requestsLastWeek: nil,
            refreshedAt: Date(),
            hourlySpendUnavailableReason: "OpenRouter's API key endpoint reports daily and weekly usage, but credits require a management key and rolling hourly usage is unavailable."
        )
    }

    private func fetchManagementKeyUsageSnapshot(apiKey: String) async throws -> OpenRouterUsageSnapshot {
        async let credits = fetchCredits(apiKey: apiKey)
        async let activity = fetchActivity(apiKey: apiKey)

        let (creditSummary, activityItems) = try await (credits, activity)
        let activitySummary = OpenRouterActivitySummary(items: activityItems, referenceDate: Date())

        return OpenRouterUsageSnapshot(
            balanceRemaining: creditSummary.totalCredits.map { $0 - creditSummary.totalUsage },
            limit: nil,
            limitRemaining: nil,
            spendLastHour: nil,
            spendLastDay: activitySummary.spendLastDay,
            spendLastWeek: activitySummary.spendLastWeek,
            requestsLastDay: activitySummary.requestsLastDay,
            requestsLastWeek: activitySummary.requestsLastWeek,
            refreshedAt: Date(),
            hourlySpendUnavailableReason: "OpenRouter's activity endpoint reports daily rows, but not rolling hourly usage."
        )
    }

    private func fetchCurrentKey(apiKey: String) async throws -> CurrentKey {
        let response: CurrentKeyResponse = try await fetch(path: "key", apiKey: apiKey)
        return response.data
    }

    private func fetchCredits(apiKey: String) async throws -> Credits {
        let response: CreditsResponse = try await fetch(path: "credits", apiKey: apiKey)
        return response.data
    }

    private func fetchActivity(apiKey: String) async throws -> [ActivityItem] {
        let response: ActivityResponse = try await fetch(path: "activity", apiKey: apiKey)
        return response.data
    }

    private func fetch<T: Decodable>(path: String, apiKey: String) async throws -> T {
        let url = configuration.baseURL.appending(path: path)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw OpenRouterUsageError.transport("OpenRouter returned a non-HTTP response.")
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            throw OpenRouterUsageError.invalidResponseStatus(httpResponse.statusCode)
        }

        return try decoder.decode(T.self, from: data)
    }
}

private struct CurrentKeyResponse: Decodable {
    let data: CurrentKey
}

private struct CurrentKey: Decodable {
    let limit: Decimal?
    let limitRemaining: Decimal?
    let usageDaily: Decimal?
    let usageWeekly: Decimal?
    let isManagementKey: Bool

    private enum CodingKeys: String, CodingKey {
        case limit
        case limitRemaining = "limit_remaining"
        case usageDaily = "usage_daily"
        case usageWeekly = "usage_weekly"
        case isManagementKey = "is_management_key"
    }
}

private struct CreditsResponse: Decodable {
    let data: Credits
}

private struct Credits: Decodable {
    let totalCredits: Decimal?
    let totalUsage: Decimal

    private enum CodingKeys: String, CodingKey {
        case totalCredits = "total_credits"
        case totalUsage = "total_usage"
    }
}

private struct ActivityResponse: Decodable {
    let data: [ActivityItem]
}

struct ActivityItem: Decodable, Equatable, Sendable {
    let date: String
    let usage: Decimal?
    let requests: Int?
}

struct OpenRouterActivitySummary: Equatable, Sendable {
    let spendLastDay: Decimal
    let spendLastWeek: Decimal
    let requestsLastDay: Int
    let requestsLastWeek: Int

    init(
        items: [ActivityItem],
        referenceDate: Date,
        calendar: Calendar = OpenRouterActivitySummary.utcCalendar
    ) {
        let currentDay = calendar.startOfDay(for: referenceDate)
        let weekStart = calendar.date(byAdding: .day, value: -6, to: currentDay) ?? currentDay

        var spendLastDay = Decimal.zero
        var spendLastWeek = Decimal.zero
        var requestsLastDay = 0
        var requestsLastWeek = 0

        for item in items {
            guard let itemDate = Self.date(from: item.date, calendar: calendar) else {
                continue
            }

            let day = calendar.startOfDay(for: itemDate)
            let usage = item.usage ?? .zero
            let requests = item.requests ?? 0

            if day == currentDay {
                spendLastDay += usage
                requestsLastDay += requests
            }

            if day >= weekStart && day <= currentDay {
                spendLastWeek += usage
                requestsLastWeek += requests
            }
        }

        self.spendLastDay = spendLastDay
        self.spendLastWeek = spendLastWeek
        self.requestsLastDay = requestsLastDay
        self.requestsLastWeek = requestsLastWeek
    }

    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()

    private static func date(from value: String, calendar: Calendar) -> Date? {
        guard value.count >= 10 else {
            return nil
        }

        let datePrefix = String(value.prefix(10))
        let components = datePrefix.split(separator: "-")
        guard components.count == 3,
              let year = Int(components[0]),
              let month = Int(components[1]),
              let day = Int(components[2])
        else {
            return nil
        }

        return calendar.date(from: DateComponents(year: year, month: month, day: day))
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private enum DotEnvFile {
    static func load(url: URL) throws -> [String: String] {
        let contents = try String(contentsOf: url, encoding: .utf8)
        var values: [String: String] = [:]

        for rawLine in contents.components(separatedBy: .newlines) {
            guard let assignment = parseLine(rawLine) else {
                continue
            }

            values[assignment.name] = assignment.value
        }

        return values
    }

    private static func parseLine(_ rawLine: String) -> (name: String, value: String)? {
        var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, !line.hasPrefix("#") else {
            return nil
        }

        if line.hasPrefix("export ") {
            line.removeFirst("export ".count)
            line = line.trimmingCharacters(in: .whitespaces)
        }

        guard let separatorIndex = line.firstIndex(of: "=") else {
            return nil
        }

        let name = line[..<separatorIndex].trimmingCharacters(in: .whitespaces)
        guard isValidName(String(name)) else {
            return nil
        }

        var value = line[line.index(after: separatorIndex)...].trimmingCharacters(in: .whitespaces)
        value = stripComment(from: value)
        value = stripMatchingQuotes(from: value.trimmingCharacters(in: .whitespaces))

        return (String(name), value)
    }

    private static func isValidName(_ name: String) -> Bool {
        guard let first = name.first, first.isLetter || first == "_" else {
            return false
        }

        return name.allSatisfy { character in
            character.isLetter || character.isNumber || character == "_"
        }
    }

    private static func stripComment(from value: String) -> String {
        guard let commentIndex = value.firstIndex(of: "#") else {
            return value
        }

        let beforeComment = value[..<commentIndex]
        guard beforeComment.last?.isWhitespace == true else {
            return value
        }

        return beforeComment.trimmingCharacters(in: .whitespaces)
    }

    private static func stripMatchingQuotes(from value: String) -> String {
        guard value.count >= 2,
              let first = value.first,
              let last = value.last,
              (first == "\"" && last == "\"") || (first == "'" && last == "'")
        else {
            return value
        }

        return String(value.dropFirst().dropLast())
    }
}
