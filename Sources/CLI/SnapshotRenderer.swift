import Foundation
import WhatIsRunningCore

struct SnapshotRenderer: Sendable {
    let style: TerminalStyle

    func render(_ snapshot: ProcessSnapshot, width: Int = Terminal.width) -> String {
        var lines: [String] = []
        lines.append(header(snapshot, width: width))
        lines.append(rule(width: width))
        lines.append(contentsOf: openRouterSection(snapshot, width: width))
        lines.append("")
        lines.append(contentsOf: flaggedSection(snapshot, width: width))
        lines.append("")
        lines.append(contentsOf: stopCommandSection(snapshot, width: width))
        lines.append("")
        lines.append(contentsOf: backgroundSection(snapshot, width: width))
        lines.append("")
        lines.append(contentsOf: commandHelp(width: width))
        return lines.joined(separator: "\n")
    }

    private func header(_ snapshot: ProcessSnapshot, width: Int) -> String {
        let title = style.bold(style.cyan("What Is Running"))
        let summary = snapshot.flaggedCount == 0
            ? style.green("no flagged activity")
            : style.yellow("\(snapshot.flaggedCount) flagged")
        let refreshed = "refreshed \(snapshot.refreshedAt.formatted(date: .omitted, time: .shortened))"
        let plainRight = "\(summary)  \(style.dim(refreshed))"
        let spacing = max(2, width - "What Is Running".count - "\(snapshot.flaggedCount) flagged  \(refreshed)".count)
        return title + String(repeating: " ", count: spacing) + plainRight
    }

    private func rule(width: Int) -> String {
        style.dim(String(repeating: "─", count: width))
    }

    private func openRouterSection(_ snapshot: ProcessSnapshot, width: Int) -> [String] {
        var lines = [style.bold("OpenRouter")]
        if let usage = snapshot.openRouterUsage {
            let balance = spendText(usage.balanceRemaining ?? usage.limitRemaining)
            let day = spendText(usage.spendLastDay)
            let week = spendText(usage.spendLastWeek)
            lines.append(metricRow([
                ("remaining", balance),
                ("today", day),
                ("week", week)
            ], width: width))
        } else if let error = snapshot.openRouterError {
            lines.append("  " + style.yellow(error.clipped(to: width - 2)))
        } else {
            lines.append("  " + style.dim("Set OPENROUTER_MANAGEMENT_API_KEY to show full spend visibility."))
        }

        return lines
    }

    private func metricRow(_ metrics: [(String, String)], width: Int) -> String {
        let cellWidth = max(18, min(28, (width - 4) / max(metrics.count, 1)))
        return "  " + metrics.map { label, value in
            "\(style.dim(label)) \(style.bold(value))".padded(to: cellWidth)
        }.joined(separator: "  ")
    }

    private func flaggedSection(_ snapshot: ProcessSnapshot, width: Int) -> [String] {
        var lines = [style.bold("Flagged Activity")]
        let rows = flaggedRows(snapshot)
        guard !rows.isEmpty else {
            lines.append("  " + style.green("No agent or model-connected activity detected."))
            return lines
        }

        lines.append(tableHeader(width: width))
        rows.prefix(18).forEach { lines.append(render(row: $0, width: width)) }
        if rows.count > 18 {
            lines.append("  " + style.dim("\(rows.count - 18) more flagged item(s). Narrow the output with future filters."))
        }

        return lines
    }

    private func backgroundSection(_ snapshot: ProcessSnapshot, width: Int) -> [String] {
        var lines = [style.bold("Other Local Listeners")]
        let rows = snapshot.backgroundListenerGroups.prefix(8).map { group in
            ActivityRow(
                pid: group.pidListDescription,
                tool: group.commandName,
                endpoint: group.endpointDescription,
                project: group.projectDirectorySummary ?? "",
                reason: group.statusDescription,
                stopCommand: ""
            )
        }

        guard !rows.isEmpty else {
            lines.append("  " + style.dim("No lower-confidence local listeners found."))
            return lines
        }

        lines.append(tableHeader(width: width))
        rows.forEach { lines.append(render(row: $0, width: width, dim: true)) }
        return lines
    }

    private func stopCommandSection(_ snapshot: ProcessSnapshot, width: Int) -> [String] {
        let commands = flaggedRows(snapshot)
            .filter { !$0.stopCommand.isEmpty }
            .uniquedByPrimaryPID()

        guard !commands.isEmpty else {
            return []
        }

        var lines = [style.bold("Suggested Stop Commands")]
        commands.prefix(8).forEach { row in
            let forceCommand = row.stopCommand.replacingOccurrences(of: "--signal term", with: "--signal kill")
            let label = "\(row.tool) PID \(row.primaryPID)"
            lines.append("  " + label.padded(to: 26) + "  " + style.cyan(row.stopCommand))
            lines.append("  " + "".padded(to: 26) + "  " + style.red(forceCommand) + "  " + style.dim("force only after term fails"))
        }

        if commands.count > 8 {
            lines.append("  " + style.dim("\(commands.count - 8) more command(s) available by PID."))
        }

        return lines.map { $0.clipped(to: max(width, 96)) }
    }

    private func commandHelp(width: Int) -> [String] {
        [
            style.bold("Commands"),
            "  " + "Refresh once:".padded(to: 14) + style.cyan("wir status"),
            "  " + "Watch:".padded(to: 14) + style.cyan("wir watch"),
            "  " + "Stop:".padded(to: 14) + style.cyan("wir stop <PID> --signal term"),
            "  " + "Force:".padded(to: 14) + style.red("wir stop <PID> --signal kill") + "  " + style.dim("use only after term fails")
        ].map { $0.clipped(to: width) }
    }

    private func flaggedRows(_ snapshot: ProcessSnapshot) -> [ActivityRow] {
        let processRows = snapshot.flaggedProcessOnlyGroups.map { group in
            ActivityRow(
                pid: group.pidListDescription,
                tool: group.commandName,
                endpoint: "no port",
                project: group.projectDirectorySummary ?? "",
                reason: group.statusDescription,
                stopCommand: group.primary.isOwnedByCurrentUser ? "wir stop \(group.primary.pid) --signal term" : ""
            )
        }

        let listenerRows = snapshot.flaggedListenerGroups.map { group in
            ActivityRow(
                pid: group.pidListDescription,
                tool: group.commandName,
                endpoint: group.endpointDescription,
                project: group.projectDirectorySummary ?? "",
                reason: group.statusDescription,
                stopCommand: group.primary.isOwnedByCurrentUser ? "wir stop \(group.primary.pid) --signal term" : ""
            )
        }

        return (processRows + listenerRows).sorted { lhs, rhs in
            if lhs.tool == rhs.tool {
                return lhs.pid < rhs.pid
            }

            return lhs.tool.localizedCaseInsensitiveCompare(rhs.tool) == .orderedAscending
        }
    }

    private func tableHeader(width: Int) -> String {
        let columns = columnWidths(width: width)
        return style.dim(
            "  "
            + "PID".padded(to: columns.pid)
            + "  "
            + "Tool".padded(to: columns.tool)
            + "  "
            + "Endpoint".padded(to: columns.endpoint)
            + "  "
            + "Project".padded(to: columns.project)
            + "  "
            + "Reason / command"
        )
    }

    private func render(row: ActivityRow, width: Int, dim: Bool = false) -> String {
        let columns = columnWidths(width: width)
        let line = "  "
            + row.pid.padded(to: columns.pid)
            + "  "
            + row.tool.padded(to: columns.tool)
            + "  "
            + row.endpoint.padded(to: columns.endpoint)
            + "  "
            + row.project.padded(to: columns.project)
            + "  "
            + row.reason.clipped(to: columns.reason)

        return dim ? style.dim(line) : line
    }

    private func columnWidths(width: Int) -> (pid: Int, tool: Int, endpoint: Int, project: Int, reason: Int) {
        if width < 90 {
            let fixed = 2 + 8 + 2 + 14 + 2 + 14 + 2
            let reason = max(18, width - fixed)
            return (8, 14, 14, 0, reason)
        }

        let project = min(24, max(16, width / 5))
        let fixed = 2 + 10 + 2 + 16 + 2 + 18 + 2 + project + 2
        return (10, 16, 18, project, max(24, width - fixed))
    }

    private func spendText(_ spend: Decimal?) -> String {
        guard let spend else {
            return "--"
        }

        return spend.formatted(.currency(code: "USD").precision(.fractionLength(2...4)))
    }
}

private extension Array where Element == ActivityRow {
    func uniquedByPrimaryPID() -> [ActivityRow] {
        var seen = Set<String>()
        return filter { seen.insert($0.primaryPID).inserted }
    }
}

private struct ActivityRow {
    let pid: String
    let tool: String
    let endpoint: String
    let project: String
    let reason: String
    let stopCommand: String

    var primaryPID: String {
        pid.split(separator: ",").first.map(String.init) ?? pid
    }
}
