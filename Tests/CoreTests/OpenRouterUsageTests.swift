import Foundation
import Testing

@testable import WhatIsRunningCore

@Suite("OpenRouter usage")
struct OpenRouterUsageTests {
    @Test("Configuration reads standard API key from environment")
    func readsAPIKeyFromEnvironment() {
        let configuration = OpenRouterUsageConfiguration(environment: [
            "OPENROUTER_API_KEY": "sk-or-v1-test",
            "OPENROUTER_BASE_URL": "https://example.test/api"
        ])

        #expect(configuration.apiKey == "sk-or-v1-test")
        #expect(configuration.managementApiKey == nil)
        #expect(configuration.baseURL.absoluteString == "https://example.test/api")
        #expect(configuration.isConfigured)
    }

    @Test("Configuration prefers management key when present")
    func prefersManagementKey() {
        let configuration = OpenRouterUsageConfiguration(environment: [
            "OPENROUTER_API_KEY": "sk-or-v1-standard",
            "OPENROUTER_MANAGEMENT_API_KEY": "sk-or-v1-management"
        ])

        #expect(configuration.apiKey == "sk-or-v1-standard")
        #expect(configuration.managementApiKey == "sk-or-v1-management")
        #expect(configuration.isConfigured)
    }

    @Test("Configuration ignores blank keys")
    func ignoresBlankKeys() {
        let configuration = OpenRouterUsageConfiguration(environment: [
            "OPENROUTER_API_KEY": " ",
            "OPENROUTER_MANAGEMENT_API_KEY": ""
        ])

        #expect(configuration.apiKey == nil)
        #expect(configuration.managementApiKey == nil)
        #expect(!configuration.isConfigured)
    }

    @Test("Configuration reads real env file")
    func readsEnvFile() throws {
        let envFileURL = try temporaryEnvFile(contents: """
        # Local development only
        OPENROUTER_API_KEY=sk-or-v1-from-file
        OPENROUTER_BASE_URL="https://example.test/api"
        """)

        let configuration = OpenRouterUsageConfiguration(environment: [:], envFileURL: envFileURL)

        #expect(configuration.apiKey == "sk-or-v1-from-file")
        #expect(configuration.baseURL.absoluteString == "https://example.test/api")
        #expect(configuration.isConfigured)
    }

    @Test("Process environment overrides env file")
    func environmentOverridesEnvFile() throws {
        let envFileURL = try temporaryEnvFile(contents: """
        OPENROUTER_API_KEY=sk-or-v1-from-file
        """)

        let configuration = OpenRouterUsageConfiguration(
            environment: ["OPENROUTER_API_KEY": "sk-or-v1-from-process"],
            envFileURL: envFileURL
        )

        #expect(configuration.apiKey == "sk-or-v1-from-process")
    }

    @Test("Regular API key fetches current-key usage without credits")
    func regularAPIKeyDoesNotFetchCredits() async throws {
        let recorder = RequestRecorder()
        MockOpenRouterURLProtocol.handler = { request in
            await recorder.record(request.url?.path)

            if request.url?.path == "/api/v1/key" {
                return (
                    200,
                    """
                    {
                      "data": {
                        "limit": 10,
                        "limit_remaining": 7.5,
                        "usage_daily": 1.25,
                        "usage_weekly": 3.5,
                        "is_management_key": false
                      }
                    }
                    """.data(using: .utf8) ?? Data()
                )
            }

            return (500, Data())
        }

        let client = OpenRouterUsageClient(
            configuration: OpenRouterUsageConfiguration(
                apiKey: "sk-or-v1-standard",
                baseURL: URL(string: "https://example.test/api/v1")!
            ),
            session: mockURLSession()
        )

        let snapshot = try await client.fetchUsageSnapshot()

        #expect(snapshot.balanceRemaining == nil)
        #expect(snapshot.limitRemaining == Decimal(string: "7.5"))
        #expect(snapshot.spendLastDay == Decimal(string: "1.25"))
        #expect(snapshot.spendLastWeek == Decimal(string: "3.5"))
        #expect(await recorder.paths == ["/api/v1/key"])
    }

    @Test("Activity summary aggregates current UTC day and trailing week")
    func activitySummaryAggregatesCurrentDayAndTrailingWeek() throws {
        let summary = OpenRouterActivitySummary(
            items: [
                ActivityItem(date: "2026-05-22 00:00:00", usage: Decimal(string: "0.25"), requests: 2),
                ActivityItem(date: "2026-05-21", usage: Decimal(string: "1.50"), requests: 3),
                ActivityItem(date: "2026-05-16", usage: Decimal(string: "2.00"), requests: 4),
                ActivityItem(date: "2026-05-15", usage: Decimal(string: "9.99"), requests: 99)
            ],
            referenceDate: try #require(utcDate(year: 2026, month: 5, day: 22))
        )

        #expect(summary.spendLastDay == Decimal(string: "0.25"))
        #expect(summary.requestsLastDay == 2)
        #expect(summary.spendLastWeek == Decimal(string: "3.75"))
        #expect(summary.requestsLastWeek == 9)
    }

    private func temporaryEnvFile(contents: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let envFileURL = directory.appending(path: ".env")
        try contents.write(to: envFileURL, atomically: true, encoding: .utf8)
        return envFileURL
    }

    private func utcDate(year: Int, month: Int, day: Int) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
    }

    private func mockURLSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockOpenRouterURLProtocol.self]
        return URLSession(configuration: configuration)
    }
}

private actor RequestRecorder {
    private var recordedPaths: [String] = []

    var paths: [String] {
        recordedPaths
    }

    func record(_ path: String?) {
        if let path {
            recordedPaths.append(path)
        }
    }
}

private final class MockOpenRouterURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) async throws -> (statusCode: Int, data: Data))?

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Task {
            do {
                guard let handler = Self.handler else {
                    throw OpenRouterUsageError.transport("Missing mock handler.")
                }

                let response = try await handler(request)
                let httpResponse = HTTPURLResponse(
                    url: request.url ?? URL(string: "https://example.test")!,
                    statusCode: response.statusCode,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )!

                client?.urlProtocol(self, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: response.data)
                client?.urlProtocolDidFinishLoading(self)
            } catch {
                client?.urlProtocol(self, didFailWithError: error)
            }
        }
    }

    override func stopLoading() {}
}
