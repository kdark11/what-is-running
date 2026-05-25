import WhatIsRunningCore
import AppKit
import SwiftUI

@main
struct WhatIsRunningApp: App {
    private let metadata = AppMetadata()
    @StateObject private var monitor = ListenerMonitor()
    @AppStorage(AgentToolPreferenceKeys.codex) private var watchesCodex = true
    @AppStorage(AgentToolPreferenceKeys.openClaw) private var watchesOpenClaw = true
    @AppStorage(AgentToolPreferenceKeys.claude) private var watchesClaude = true
    @AppStorage(AgentToolPreferenceKeys.openCode) private var watchesOpenCode = true

    var body: some Scene {
        MenuBarExtra(menuTitle, systemImage: menuIconName) {
            ListenerMenuView(metadata: metadata, monitor: monitor)
        }
        .menuBarExtraStyle(.window)
    }

    private var menuTitle: String {
        flaggedCount == 0 ? metadata.displayName : "\(metadata.displayName) \(flaggedCount)"
    }

    private var menuIconName: String {
        flaggedCount == 0 ? "figure.run.circle" : "figure.run.circle.fill"
    }

    private var flaggedCount: Int {
        monitor.flaggedCount(configuration: detectionConfiguration)
    }

    private var detectionConfiguration: ProcessDetectionConfiguration {
        ProcessDetectionConfiguration(enabledAgentToolIDs: enabledAgentToolIDs)
    }

    private var enabledAgentToolIDs: Set<String> {
        var ids = Set<String>()
        if watchesCodex { ids.insert("codex") }
        if watchesOpenClaw { ids.insert("openclaw") }
        if watchesClaude { ids.insert("claude") }
        if watchesOpenCode { ids.insert("opencode") }
        return ids
    }
}

private enum AgentToolPreferenceKeys {
    static let codex = "watchedAgentTool.codex"
    static let openClaw = "watchedAgentTool.openclaw"
    static let claude = "watchedAgentTool.claude"
    static let openCode = "watchedAgentTool.opencode"
}

private struct ListenerMenuView: View {
    let metadata: AppMetadata
    @ObservedObject var monitor: ListenerMonitor
    @State private var showBackgroundServices = false
    @State private var pendingTerminationTarget: TerminationTarget?
    @AppStorage(AgentToolPreferenceKeys.codex) private var watchesCodex = true
    @AppStorage(AgentToolPreferenceKeys.openClaw) private var watchesOpenClaw = true
    @AppStorage(AgentToolPreferenceKeys.claude) private var watchesClaude = true
    @AppStorage(AgentToolPreferenceKeys.openCode) private var watchesOpenCode = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let pendingTerminationTarget {
                TerminationConfirmationView(
                    target: pendingTerminationTarget,
                    isTerminating: monitor.isTerminating,
                    onCancel: {
                        self.pendingTerminationTarget = nil
                    },
                    onTerminate: { signal in
                        Task {
                            switch pendingTerminationTarget {
                            case .listenerGroup(let group):
                                await monitor.terminate(group, signal: signal)
                            case .observedProcessGroup(let group):
                                await monitor.terminate(group, signal: signal)
                            }
                            self.pendingTerminationTarget = nil
                        }
                    }
                )
            } else {
                header

                Divider()

                openRouterDashboard

                Divider()

                content

                Divider()

                footer
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(width: pendingTerminationTarget == nil ? 360 : 430)
        .frame(maxHeight: panelMaxHeight)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.94))
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "figure.run.circle.fill")
                .font(.system(size: 28))
                .foregroundStyle(.blue)

            VStack(alignment: .leading, spacing: 2) {
                Text(metadata.displayName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.primary)

                Text(summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()
        }
    }

    private var summary: String {
        if monitor.isRefreshing {
            return "Scanning local services..."
        }

        if let lastRefreshed = monitor.lastRefreshed {
            return "\(flaggedCount) flagged, \(backgroundGroups.count) other · \(lastRefreshed.formatted(date: .omitted, time: .shortened))"
        }

        return metadata.statusSummary
    }

    private var panelMaxHeight: CGFloat {
        let availableHeight = activeVisibleFrame.height - 16

        return pendingTerminationTarget == nil
            ? availableHeight
            : min(availableHeight, 460)
    }

    private var contentHeight: CGFloat {
        min(estimatedServicesHeight, max(panelMaxHeight - 294, 260))
    }

    private var estimatedServicesHeight: CGFloat {
        var height: CGFloat = 106

        height += CGFloat(flaggedProcessOnlyGroups.count) * 72
        height += CGFloat(min(priorityGroups.count, 5)) * 72

        if priorityGroups.count > 5 {
            height += 24
        }

        if !backgroundGroups.isEmpty {
            height += 44
            if showBackgroundServices {
                height += CGFloat(backgroundGroups.count) * 58
            }
        }

        return height
    }

    private var openRouterDashboard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "creditcard.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.purple)

                Text("OpenRouter spend")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                if monitor.isRefreshingOpenRouterUsage {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.6)
                }
            }

            HStack(spacing: 8) {
                SpendMetricCell(title: "Credit Balance", value: creditBalanceText, subtitle: creditBalanceSubtitle)
                SpendMetricCell(title: "1 day usage", value: spendText(monitor.openRouterUsage?.spendLastDay), subtitle: requestText(monitor.openRouterUsage?.requestsLastDay))
                SpendMetricCell(title: "1 week usage", value: spendText(monitor.openRouterUsage?.spendLastWeek), subtitle: requestText(monitor.openRouterUsage?.requestsLastWeek))
            }

            if let openRouterErrorMessage = monitor.openRouterErrorMessage {
                Text(openRouterErrorMessage)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            } else if let usage = monitor.openRouterUsage {
                Text(openRouterBalanceText(usage))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text("Set OPENROUTER_MANAGEMENT_API_KEY to enable full local-only spend visibility.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }

    private var activeVisibleFrame: CGRect {
        let mouseLocation = NSEvent.mouseLocation
        return NSScreen.screens
            .first { NSMouseInRect(mouseLocation, $0.frame, false) }?
            .visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 800, height: 720)
    }

    @ViewBuilder
    private var content: some View {
        if let errorMessage = monitor.errorMessage {
            Text(errorMessage)
                .font(.callout)
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if monitor.listenerGroups.isEmpty && flaggedProcessOnlyGroups.isEmpty {
            Text("No local listeners or flagged processes found.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ScrollView(.vertical) {
                services
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, 8)
            }
            .scrollIndicators(.visible)
            .frame(height: contentHeight, alignment: .top)
        }
    }

    private var services: some View {
        VStack(alignment: .leading, spacing: 10) {
            watchedTools

            if priorityGroups.isEmpty && flaggedProcessOnlyGroups.isEmpty {
                EmptyStateRow()
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(flaggedProcessOnlyGroups) { group in
                        ObservedProcessRow(group: group, detectionConfiguration: detectionConfiguration) {
                            pendingTerminationTarget = .observedProcessGroup(group)
                        }
                    }

                    ForEach(priorityGroups.prefix(5)) { group in
                        ListenerGroupRow(group: group, detectionConfiguration: detectionConfiguration) {
                            pendingTerminationTarget = .listenerGroup(group)
                        }
                    }

                    if priorityGroups.count > 5 {
                        Text("\(priorityGroups.count - 5) more developer service(s)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.leading, 40)
                    }
                }
            }

            if !backgroundGroups.isEmpty {
                Divider()
                backgroundSummary
            }
        }
    }

    private var backgroundSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                showBackgroundServices.toggle()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: showBackgroundServices ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)

                    Text("\(backgroundGroups.count) other service(s)")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.primary)

                    Spacer()

                    Text("lower confidence")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)

            if showBackgroundServices {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(backgroundGroups) { group in
                        ListenerGroupRow(group: group, detectionConfiguration: detectionConfiguration, isCompact: true) {
                            pendingTerminationTarget = .listenerGroup(group)
                        }
                    }
                }
            }
        }
    }

    private var watchedTools: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Watched agent tools")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Codex", isOn: $watchesCodex)
                    Toggle("OpenClaw", isOn: $watchesOpenClaw)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Claude Code", isOn: $watchesClaude)
                    Toggle("OpenCode", isOn: $watchesOpenCode)
                }
            }
            .toggleStyle(.checkbox)
            .font(.caption)
        }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button(monitor.isRefreshing ? "Refreshing..." : "Refresh") {
                Task {
                    await monitor.refresh()
                }
            }
            .disabled(monitor.isRefreshing)

            Spacer()

            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
        }
    }

    private var priorityGroups: [PortListenerGroup] {
        monitor.priorityGroups(configuration: detectionConfiguration)
    }

    private var backgroundGroups: [PortListenerGroup] {
        monitor.backgroundGroups(configuration: detectionConfiguration)
    }

    private var flaggedProcessOnlyGroups: [ObservedProcessGroup] {
        monitor.flaggedProcessOnlyGroups(configuration: detectionConfiguration)
    }

    private var flaggedCount: Int {
        monitor.flaggedCount(configuration: detectionConfiguration)
    }

    private var creditBalanceText: String {
        guard let usage = monitor.openRouterUsage else {
            return "--"
        }

        if let balanceRemaining = usage.balanceRemaining {
            return spendText(balanceRemaining)
        }

        if let limitRemaining = usage.limitRemaining {
            return spendText(limitRemaining)
        }

        return "--"
    }

    private var creditBalanceSubtitle: String {
        guard let usage = monitor.openRouterUsage else {
            return "available"
        }

        if usage.balanceRemaining != nil {
            return "remaining"
        }

        if usage.limitRemaining != nil {
            return "limit remaining"
        }

        return "available"
    }

    private func spendText(_ spend: Decimal?) -> String {
        guard let spend else {
            return "--"
        }

        return spend.formatted(.currency(code: "USD").precision(.fractionLength(2...4)))
    }

    private func requestText(_ requests: Int?) -> String {
        guard let requests else {
            return "usage"
        }

        return "\(requests) request\(requests == 1 ? "" : "s")"
    }

    private func openRouterBalanceText(_ usage: OpenRouterUsageSnapshot) -> String {
        if let limitRemaining = usage.limitRemaining {
            return "Limit remaining \(spendText(limitRemaining)) · \(usage.refreshedAt.formatted(date: .omitted, time: .shortened))"
        }

        if let balanceRemaining = usage.balanceRemaining {
            return "Credits remaining \(spendText(balanceRemaining)) · \(usage.refreshedAt.formatted(date: .omitted, time: .shortened))"
        }

        return "Updated \(usage.refreshedAt.formatted(date: .omitted, time: .shortened))"
    }

    private var detectionConfiguration: ProcessDetectionConfiguration {
        ProcessDetectionConfiguration(enabledAgentToolIDs: enabledAgentToolIDs)
    }

    private var enabledAgentToolIDs: Set<String> {
        var ids = Set<String>()
        if watchesCodex { ids.insert("codex") }
        if watchesOpenClaw { ids.insert("openclaw") }
        if watchesClaude { ids.insert("claude") }
        if watchesOpenCode { ids.insert("opencode") }
        return ids
    }
}

private struct SpendMetricCell: View {
    let title: String
    let value: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            Text(value)
                .font(.callout.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.08)))
        .help(subtitle)
    }
}

private struct EmptyStateRow: View {
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(.green)

            VStack(alignment: .leading, spacing: 2) {
                Text("No developer services detected")
                    .font(.callout.weight(.semibold))

                Text("Other local services are summarized below.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}

private struct ListenerGroupRow: View {
    let group: PortListenerGroup
    let detectionConfiguration: ProcessDetectionConfiguration
    var isCompact = false
    var onStop: (() -> Void)?

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: iconName)
                .font(.system(size: isCompact ? 14 : 16, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: 28, height: 28)
                .background(Circle().fill(iconColor.opacity(0.16)))

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(group.commandName)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer()

                    Text(group.endpointDescription)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(group.statusDescription(configuration: detectionConfiguration))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let projectDirectorySummary = group.projectDirectorySummary {
                        Text("·")
                            .font(.caption)
                            .foregroundStyle(.tertiary)

                        Text(projectDirectorySummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.tertiary)

                    Text(group.pidSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }

            if onStop != nil {
                Button("Stop") {
                    onStop?()
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(onStop == nil || !group.canTerminate)
                .help(group.terminationHelpText)
            }
        }
        .padding(.vertical, isCompact ? 4 : 6)
        .contentShape(Rectangle())
        .help(group.helpText)
    }

    private var iconName: String {
        switch group.category(configuration: detectionConfiguration) {
        case .developer:
            return "terminal.fill"
        case .application:
            return "app.fill"
        case .system:
            return "gearshape.fill"
        }
    }

    private var iconColor: Color {
        switch group.category(configuration: detectionConfiguration) {
        case .developer:
            return .blue
        case .application:
            return .teal
        case .system:
            return .secondary
        }
    }
}

private struct ObservedProcessRow: View {
    let group: ObservedProcessGroup
    let detectionConfiguration: ProcessDetectionConfiguration
    var onStop: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "terminal.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.blue)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.blue.opacity(0.16)))

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(group.commandName)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer()

                    Text("no port")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(group.statusDescription(configuration: detectionConfiguration))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if let projectDirectorySummary = group.projectDirectorySummary {
                        Text("·")
                            .font(.caption)
                            .foregroundStyle(.tertiary)

                        Text(projectDirectorySummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.tertiary)

                    Text(group.pidSummary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }

            Button("Stop", action: onStop)
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!group.canTerminate)
                .help(group.terminationHelpText)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .help(group.helpText)
    }
}

private enum TerminationTarget: Identifiable {
    case listenerGroup(PortListenerGroup)
    case observedProcessGroup(ObservedProcessGroup)

    var id: String {
        switch self {
        case .listenerGroup(let group):
            return group.id
        case .observedProcessGroup(let group):
            return group.id
        }
    }

    var commandName: String {
        switch self {
        case .listenerGroup(let group):
            return group.commandName
        case .observedProcessGroup(let group):
            return group.commandName
        }
    }

    var pidDescription: String {
        switch self {
        case .listenerGroup(let group):
            return group.pidListDescription
        case .observedProcessGroup(let group):
            return group.pidListDescription
        }
    }

    var portDescription: String {
        switch self {
        case .listenerGroup(let group):
            return group.portListDescription
        case .observedProcessGroup:
            return "No listening port detected"
        }
    }

    var ownershipDescription: String {
        switch self {
        case .listenerGroup(let group):
            return group.ownershipDescription
        case .observedProcessGroup(let group):
            return group.ownershipDescription
        }
    }

    var environmentVariableSummary: String? {
        switch self {
        case .listenerGroup(let group):
            return group.environmentVariableSummary
        case .observedProcessGroup(let group):
            return group.environmentVariableSummary
        }
    }

    var projectDirectorySummary: String? {
        switch self {
        case .listenerGroup(let group):
            return group.projectDirectorySummary
        case .observedProcessGroup(let group):
            return group.projectDirectorySummary
        }
    }

    var commandSummary: String? {
        switch self {
        case .listenerGroup(let group):
            return group.primary.commandSummary
        case .observedProcessGroup(let group):
            return group.commandSummary
        }
    }

    var executablePath: String? {
        switch self {
        case .listenerGroup(let group):
            return group.primary.executablePath
        case .observedProcessGroup(let group):
            return group.executablePath
        }
    }

    var childProcessSummary: String? {
        switch self {
        case .listenerGroup(let group):
            return group.childProcessSummary
        case .observedProcessGroup:
            return nil
        }
    }

    var processCount: Int {
        switch self {
        case .listenerGroup(let group):
            return group.processCount
        case .observedProcessGroup(let group):
            return group.processes.count
        }
    }
}

private struct TerminationConfirmationView: View {
    let target: TerminationTarget
    let isTerminating: Bool
    let onCancel: () -> Void
    let onTerminate: (ProcessSignal) -> Void
    @State private var isForceKillArmed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title2)
                    .foregroundStyle(.orange)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Stop \(target.commandName)?")
                        .font(.headline)

                    Text("Review the exact process details before sending a signal.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                detailRow("Signal", "Interrupt sends SIGINT. Terminate sends SIGTERM. Force Kill sends SIGKILL.")
                detailRow("PID", target.pidDescription)
                detailRow("Port", target.portDescription)
                detailRow("Owner", target.ownershipDescription)

                if let projectDirectorySummary = target.projectDirectorySummary {
                    detailRow("Project", projectDirectorySummary)
                }

                if let environmentVariableSummary = target.environmentVariableSummary {
                    detailRow("Environment", environmentVariableSummary)
                }

                if let command = target.commandSummary {
                    detailRow("Command", command)
                }

                if let executablePath = target.executablePath {
                    detailRow("Path", executablePath)
                }

                if let childProcessSummary = target.childProcessSummary {
                    detailRow("Child Processes", childProcessSummary)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.08)))

            if target.processCount > 1 {
                Text("This will target \(target.processCount) related process IDs in this listener group.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Interrupt") {
                    onTerminate(.interrupt)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(isTerminating)
                .help("Interrupt sends SIGINT, similar to pressing Control-C in many terminal sessions.")

                Button("Terminate") {
                    onTerminate(.terminate)
                }
                .disabled(isTerminating)

                Button(isForceKillArmed ? "Confirm Force Kill" : "Force Kill") {
                    if isForceKillArmed {
                        onTerminate(.kill)
                    } else {
                        isForceKillArmed = true
                    }
                }
                .foregroundStyle(.red)
                .disabled(isTerminating)
                .help("Force Kill sends SIGKILL and should only be used when Terminate does not work.")
            }
        }
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            Text(value)
                .font(.caption)
                .textSelection(.enabled)
                .lineLimit(3)
        }
    }
}
