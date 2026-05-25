import Testing

@testable import WhatIsRunningCore

@Suite("AppMetadata")
struct AppMetadataTests {
    @Test("Provides stable default product metadata")
    func defaults() {
        let metadata = AppMetadata()

        #expect(metadata.displayName == "What Is Running")
        #expect(metadata.version == "0.1.0")
        #expect(metadata.statusSummary.isEmpty == false)
    }
}
