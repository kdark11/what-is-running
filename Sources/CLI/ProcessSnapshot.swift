import Foundation
import WhatIsRunningCore

struct ProcessSnapshot: Sendable {
    let listenerGroups: [PortListenerGroup]
    let observedGroups: [ObservedProcessGroup]
    let openRouterUsage: OpenRouterUsageSnapshot?
    let openRouterError: String?
    let refreshedAt: Date

    var flaggedListenerGroups: [PortListenerGroup] {
        listenerGroups.filter { $0.category == .developer }
    }

    var backgroundListenerGroups: [PortListenerGroup] {
        listenerGroups.filter { $0.category != .developer }
    }

    var flaggedProcessOnlyGroups: [ObservedProcessGroup] {
        let listenerPIDs = Set(listenerGroups.flatMap { $0.listeners.map(\.pid) })
        let processOnlyRecords = observedGroups
            .flatMap(\.processes)
            .filter { !listenerPIDs.contains($0.pid) }

        return ObservedProcessGroup.groups(from: processOnlyRecords)
    }

    var flaggedCount: Int {
        flaggedListenerGroups.count + flaggedProcessOnlyGroups.count
    }
}

struct ProcessSnapshotLoader: Sendable {
    private let portDiscovery: any PortListenerDiscovering
    private let processDiscovery: any ObservedProcessDiscovering
    private let openRouterUsageFetcher: (any OpenRouterUsageFetching)?

    init(
        portDiscovery: any PortListenerDiscovering = ShellPortListenerDiscovery(),
        processDiscovery: any ObservedProcessDiscovering = ShellObservedProcessDiscovery(),
        openRouterUsageFetcher: (any OpenRouterUsageFetching)? = OpenRouterUsageConfiguration().isConfigured
            ? OpenRouterUsageClient()
            : nil
    ) {
        self.portDiscovery = portDiscovery
        self.processDiscovery = processDiscovery
        self.openRouterUsageFetcher = openRouterUsageFetcher
    }

    func load() async throws -> ProcessSnapshot {
        async let listeners = portDiscovery.discoverPortListeners()
        async let processes = processDiscovery.discoverObservedProcesses()
        async let usage = fetchOpenRouterUsage()

        let listenerGroups = try await PortListenerGroup.groups(from: listeners)
        let observedGroups = try await ObservedProcessGroup.groups(from: processes)
        let usageResult = await usage

        return ProcessSnapshot(
            listenerGroups: listenerGroups,
            observedGroups: observedGroups,
            openRouterUsage: usageResult.snapshot,
            openRouterError: usageResult.error,
            refreshedAt: Date()
        )
    }

    private func fetchOpenRouterUsage() async -> (snapshot: OpenRouterUsageSnapshot?, error: String?) {
        guard let openRouterUsageFetcher else {
            return (nil, nil)
        }

        do {
            return (try await openRouterUsageFetcher.fetchUsageSnapshot(), nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }
}
