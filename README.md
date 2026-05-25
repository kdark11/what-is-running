# What Is Running

Ever close every terminal window and still feel like something is quietly sipping your model credits in the background? Ever run OpenClaw only to find out somewhere along the way your Claw created a Cron job you didn't know about or were not paying attention to?

What Is Running is a small macOS utility for that moment. It sits in the menu bar, watches for local developer services and agentic coding tools, explains why they look interesting, and gives you an explicit way to stop the ones you own.

It was inspired by a real OpenClaw process that kept running in the background after the visible work was done and continued using OpenRouter credits for about a week. 

The goal with this project was to create a focused tool quickly see processes I may want to manually stop if they are consuming tokens and pull in OpenRouter usage & credits so I don't have to continually visit Openrouter. 

## What It Is

What Is Running ships as a Swift Package Manager project with:

- `what-is-running`: a macOS menu bar app built with SwiftUI.
- `wir`: a terminal companion for SSH sessions, IDE terminals, and text-first workflows.
- `WhatIsRunningCore`: shared discovery, detection, redaction, grouping, OpenRouter usage, and termination policy.

The app is local-first and intentionally focused. It is not a full Activity Monitor replacement.

## Features

- Finds local TCP listeners on `127.0.0.1`, `::1`, `0.0.0.0`, and `::`.
- Flags known agent tools: Codex, OpenClaw, Claude Code, and OpenCode.
- Flags common development runtimes and servers such as Node, Python, Bun, Deno, Uvicorn, Cargo, Go, npm, pnpm, and Yarn.
- Detects attention-worthy agent or model-connected processes even when they are not listening on a port.
- Shows PID, owner, port, launch date text, executable path, project hint, child processes, and a redacted command summary when available.
- Surfaces provider hints for OpenRouter, OpenAI, Anthropic, model-related names, and API-key-like command metadata.
- Shows relevant environment variable names only. Values are not displayed.
- Groups related listeners and observed processes so repeated records are easier to reason about.
- Requires explicit user action before sending `SIGINT`, `SIGTERM`, or `SIGKILL`.
- Refuses to stop processes owned by another user.
- Optionally shows local-only OpenRouter spend and credit visibility when configured.
- Logs privacy-safe diagnostics without raw command output.

## Non-Goals

- No automatic process killing.
- No privileged helper.
- No telemetry by default.
- No full environment variable inspection.
- No management of root-owned or other-user processes.
- No notifications, history, allowlists, diagnostics export, or launch-at-login yet.

## Requirements

- macOS 14 or newer
- Xcode with Swift 6 support
- Git

## Quick Start

```sh
git clone <repository-url>
cd <repository-folder>
swift test
swift run what-is-running
```

After launch, click What Is Running in the macOS menu bar to view flagged processes, local listeners, OpenRouter usage if configured, refresh controls, stop controls, and Quit.

The executable product is named `what-is-running`.

## Menu Bar App

Run from the repository root:

```sh
swift run what-is-running
```

The menu bar app refreshes on an interval and can be refreshed manually. It shows:

- Flagged agent or development activity.
- Other local listeners.
- Process name, PID, port, owner state, project hint, and reason for flagging.
- Redacted command details when available.
- Stop controls for current-user processes.

Stopping a process requires confirmation. Prefer gentler signals before force kill:

- `SIGINT`: interrupt, similar to Control-C in many terminal sessions.
- `SIGTERM`: graceful termination.
- `SIGKILL`: force kill, only when gentler signals fail.

## Terminal Companion

Print one snapshot:

```sh
swift run wir status
```

Watch with the default 15-second interval:

```sh
swift run wir watch
```

Choose a different interval:

```sh
swift run wir watch --interval 5
```

Stop a discovered current-user process:

```sh
swift run wir stop <PID> --signal term
```

Available signals:

```sh
swift run wir stop <PID> --signal int
swift run wir stop <PID> --signal term
swift run wir stop <PID> --signal kill
```

`term` is the default. The CLI prints explicit stop commands so the PID and signal stay visible before you run anything destructive.

## OpenRouter Usage

OpenRouter visibility is optional and disabled by default. It does not send local process data to OpenRouter.

Set a management API key in your shell for the full spend dashboard:

```sh
OPENROUTER_MANAGEMENT_API_KEY=sk-or-v1-your-management-key swift run what-is-running
```

Or create a local `.env` file in the directory where you launch the app:

```sh
OPENROUTER_MANAGEMENT_API_KEY=sk-or-v1-your-management-key
```

Supported environment variables:

- `OPENROUTER_MANAGEMENT_API_KEY`: recommended. Enables account credit balance, daily activity usage, weekly activity usage, and request counts.
- `OPENROUTER_API_KEY`: optional fallback. Enables usage and limit details for that specific key, but not account credit balance or activity request counts.
- `OPENROUTER_BASE_URL`: optional override for development or testing.

For this app's daily spend, weekly spend, and total credit visibility, you only need `OPENROUTER_MANAGEMENT_API_KEY`. A regular model API key is useful for apps that make LLM calls, but it is not required for What Is Running's full OpenRouter usage dashboard.

`.env` files are ignored by git. Never commit provider keys.

## Common Commands

```sh
swift build
swift test
swift package show-executables
swift run what-is-running
swift run wir status
swift run wir watch --interval 15
xed .
swift package clean
```

## Project Structure

```text
.
├── Package.swift
├── Sources
│   ├── App      # SwiftUI menu bar app
│   ├── CLI      # wir command parsing and terminal rendering
│   └── Core     # discovery, parsing, detection, redaction, grouping, usage, termination
├── Tests
│   └── CoreTests
├── .github
│   └── workflows
├── AGENTS.md
├── CONTRIBUTING.md
├── SECURITY.md
└── LICENSE
```

## Architecture

Shared behavior belongs in `Sources/Core`. UI-specific behavior belongs in `Sources/App`. Terminal formatting and command handling belong in `Sources/CLI`.

System-facing work is kept behind protocols so tests can use fakes instead of launching real commands, making provider calls, or killing real processes.

Current discovery uses native macOS tools:

- `/usr/sbin/lsof -nP -iTCP -sTCP:LISTEN`
- `/bin/ps -axo pid=,user=,lstart=,command=`
- `/bin/ps -axo pid=,ppid=,user=,command=`
- `/bin/ps -axo pid=,ppid=,user=,lstart=,command=`

Command strings are treated as sensitive. Redaction happens before command summaries reach UI, CLI output, logs, fixtures, or diagnostics.

## Security And Privacy

What Is Running observes local process metadata, so the project is conservative by design.

- No telemetry by default.
- No automatic process termination.
- No elevated privileges.
- No process data leaves your Mac by default.
- Command summaries are redacted before display.
- Logs do not include raw command output.
- Environment variable values are not displayed.
- Provider credentials are optional and must not be committed.

To watch privacy-safe diagnostic logs while the app is running:

```sh
/usr/bin/log stream --predicate 'subsystem == "WhatIsRunning"' --style compact
```

## Troubleshooting

### `error: no executable product named '<folder-name>'`

SwiftPM runs executable products declared in `Package.swift`, not the folder name.

Use:

```sh
swift run what-is-running
```

or:

```sh
swift run wir status
```

### The menu bar app shows no processes

This can be normal if no relevant local listeners or flagged processes are running. Try starting a local development server, then refresh the menu.

### OpenRouter usage is unavailable

Make sure `OPENROUTER_MANAGEMENT_API_KEY` is set in the environment used to launch the app, or in a local `.env` file in the launch directory. A regular `OPENROUTER_API_KEY` only enables limited current-key usage visibility.

### A process cannot be stopped

What Is Running only stops processes owned by the current user. macOS may also deny a signal, or the process may have exited before the app refreshed.

## Contributing

I won't be actively accepting contribution to this project. I built this tool to scratch my own itch and learn a little bit of Swift along the way. If you like this little project, fork it and build something even better. 

## License

What Is Running is available under the MIT License. See [LICENSE](./LICENSE).
