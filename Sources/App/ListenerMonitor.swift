import WhatIsRunningCore
import Foundation
import OSLog

@MainActor
final class ListenerMonitor: ObservableObject {
    @Published private(set) var listeners: [PortListener] = []
    @Published private(set) var observedProcesses: [ObservedProcess] = []
    @Published private(set) var openRouterUsage: OpenRouterUsageSnapshot?
    @Published private(set) var isRefreshing = false
    @Published private(set) var isRefreshingOpenRouterUsage = false
    @Published private(set) var isTerminating = false
    @Published private(set) var lastRefreshed: Date?
    @Published private(set) var errorMessage: String?
    @Published private(set) var openRouterErrorMessage: String?

    private let discovery: PortListenerDiscovering
    private let processDiscovery: ObservedProcessDiscovering
    private let terminationService: ProcessTerminationService
    private let openRouterUsageFetcher: OpenRouterUsageFetching?
    private let refreshInterval: Duration
    private let logger = Logger(subsystem: "WhatIsRunning", category: "ListenerMonitor")
    private var refreshTask: Task<Void, Never>?

    var listenerGroups: [PortListenerGroup] {
        PortListenerGroup.groups(from: listeners)
    }

    var priorityGroups: [PortListenerGroup] {
        listenerGroups.filter { $0.category == .developer }
    }

    func priorityGroups(configuration: ProcessDetectionConfiguration) -> [PortListenerGroup] {
        listenerGroups.filter { $0.category(configuration: configuration) == .developer }
    }

    var backgroundGroups: [PortListenerGroup] {
        listenerGroups.filter { $0.category != .developer }
    }

    func backgroundGroups(configuration: ProcessDetectionConfiguration) -> [PortListenerGroup] {
        listenerGroups.filter { $0.category(configuration: configuration) != .developer }
    }

    var flaggedProcessOnlyGroups: [ObservedProcessGroup] {
        let listenerPIDs = Set(listeners.map(\.pid))
        return ObservedProcessGroup.groups(from: observedProcesses.filter { !listenerPIDs.contains($0.pid) })
    }

    func flaggedProcessOnlyGroups(configuration: ProcessDetectionConfiguration) -> [ObservedProcessGroup] {
        let listenerPIDs = Set(listeners.map(\.pid))
        let filteredProcesses = observedProcesses.filter { process in
            !listenerPIDs.contains(process.pid)
                && process.detectionResult(configuration: configuration).isAttentionWorthy
        }

        return ObservedProcessGroup.groups(from: filteredProcesses)
    }

    var flaggedCount: Int {
        priorityGroups.count + flaggedProcessOnlyGroups.count
    }

    func flaggedCount(configuration: ProcessDetectionConfiguration) -> Int {
        priorityGroups(configuration: configuration).count + flaggedProcessOnlyGroups(configuration: configuration).count
    }

    init(
        discovery: PortListenerDiscovering = ShellPortListenerDiscovery(),
        processDiscovery: ObservedProcessDiscovering = ShellObservedProcessDiscovery(),
        terminationService: ProcessTerminationService = ProcessTerminationService(),
        openRouterUsageFetcher: OpenRouterUsageFetching? = OpenRouterUsageConfiguration().isConfigured
            ? OpenRouterUsageClient()
            : nil,
        refreshInterval: Duration = .seconds(15)
    ) {
        self.discovery = discovery
        self.processDiscovery = processDiscovery
        self.terminationService = terminationService
        self.openRouterUsageFetcher = openRouterUsageFetcher
        self.refreshInterval = refreshInterval
        start()
    }

    deinit {
        refreshTask?.cancel()
    }

    func start() {
        guard refreshTask == nil else {
            logger.debug("Ignoring start request because monitor is already running")
            return
        }

        logger.info("Starting listener monitor")
        refreshTask = Task { [weak self] in
            await self?.refresh()

            while !Task.isCancelled {
                try? await Task.sleep(for: self?.refreshInterval ?? .seconds(15))
                await self?.refresh()
            }
        }
    }

    func refresh() async {
        guard !isRefreshing else {
            logger.debug("Ignoring refresh request because a refresh is already running")
            return
        }

        logger.info("Refreshing local TCP listener and flagged process lists")
        isRefreshing = true
        defer { isRefreshing = false }

        do {
            async let discoveredListeners = discovery.discoverPortListeners()
            async let discoveredProcesses = processDiscovery.discoverObservedProcesses()
            listeners = try await discoveredListeners
            observedProcesses = try await discoveredProcesses
            lastRefreshed = Date()
            errorMessage = nil
            logger.info("Refresh finished with \(self.listeners.count) listener(s) and \(self.observedProcesses.count) flagged process(es)")
        } catch {
            errorMessage = error.localizedDescription
            logger.error("Refresh failed: \(error.localizedDescription, privacy: .public)")
        }

        await refreshOpenRouterUsage()
    }

    func refreshOpenRouterUsage() async {
        guard let openRouterUsageFetcher else {
            openRouterUsage = nil
            openRouterErrorMessage = nil
            return
        }

        guard !isRefreshingOpenRouterUsage else {
            logger.debug("Ignoring OpenRouter refresh request because one is already running")
            return
        }

        logger.info("Refreshing OpenRouter usage")
        isRefreshingOpenRouterUsage = true
        defer { isRefreshingOpenRouterUsage = false }

        do {
            openRouterUsage = try await openRouterUsageFetcher.fetchUsageSnapshot()
            openRouterErrorMessage = nil
        } catch {
            openRouterErrorMessage = error.localizedDescription
            logger.error("OpenRouter usage refresh failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func terminate(_ group: PortListenerGroup, signal: ProcessSignal) async {
        guard !isTerminating else {
            logger.debug("Ignoring termination request because one is already running")
            return
        }

        logger.info("Terminating \(group.commandName, privacy: .public) with \(signal.displayName, privacy: .public)")
        isTerminating = true
        defer { isTerminating = false }

        do {
            try await terminationService.terminate(ProcessTerminationRequest(group: group, signal: signal))
            errorMessage = nil
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
            logger.error("Termination failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func terminate(_ group: ObservedProcessGroup, signal: ProcessSignal) async {
        guard !isTerminating else {
            logger.debug("Ignoring termination request because one is already running")
            return
        }

        logger.info("Terminating \(group.commandName, privacy: .public) with \(signal.displayName, privacy: .public)")
        isTerminating = true
        defer { isTerminating = false }

        do {
            try await terminationService.terminate(ProcessTerminationRequest(processGroup: group, signal: signal))
            errorMessage = nil
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
            logger.error("Termination failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
