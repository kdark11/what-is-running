# AGENTS.md

## Project Summary

What Is Running is an open-source macOS developer utility for noticing, understanding, and safely stopping local background activity.

It ships as two Swift Package Manager executables:

- `what-is-running`: a SwiftUI menu bar utility.
- `wir`: a terminal companion for SSH sessions, IDE terminals, and text-first workflows.

Both entry points share `WhatIsRunningCore`. The core library discovers local TCP listeners, identifies likely developer or AI-agent processes, redacts sensitive command details, groups related process records, optionally shows OpenRouter usage, and enforces conservative termination policy.

This is not a generic Activity Monitor replacement. It is a focused sentinel for local developer services and agentic coding workflows that may keep running after active use has ended.

## Product Principles

1. Prefer clarity over cleverness.
2. Prefer explicit confirmation over surprise.
3. Prefer explainable heuristics over opaque scoring.
4. Prefer least privilege over convenience.
5. Prefer narrow, reliable behavior over broad but noisy detection.
6. Protect secrets aggressively.
7. Keep dangerous actions visible, intentional, and policy-checked.

## Current Behavior

The app can:

- Discover local TCP listeners on `127.0.0.1`, `::1`, `0.0.0.0`, and `::`.
- Enrich listener data with PID, owner, launch date text, executable path, command name, redacted command summary, child processes, process identity, and likely project directory.
- Detect attention-worthy agent or model-connected processes that are not listening on a port.
- Highlight known agent tools: Codex, OpenClaw, Claude Code, and OpenCode.
- Highlight common local development runtimes and servers such as Node, Python, Bun, Deno, Uvicorn, Cargo, Go, npm, pnpm, and Yarn.
- Surface provider hints for OpenRouter, OpenAI, Anthropic, model-related names, and API-key-like command metadata.
- Show useful environment variable names inferred from command metadata, never values.
- Group related listeners and observed processes.
- Distinguish current-user processes from processes the app should not manage.
- Require explicit user action before sending `SIGINT`, `SIGTERM`, or `SIGKILL`.
- Deny termination for processes not owned by the current user.
- Refresh process state after termination attempts.
- Optionally show local-only OpenRouter spend and credit visibility when a key is configured through environment variables or a local `.env` file.

Known limits:

- Discovery is shell-backed with native macOS tools such as `lsof` and `ps`.
- Direct environment inspection is not implemented.
- Settings are minimal and mostly limited to watched agent-tool toggles.
- Notifications, activity history, allowlists, diagnostics export, launch-at-login, and a privileged helper are not implemented.
- The project should continue to operate without elevated privileges unless a future design explicitly justifies otherwise.

## Repository Map

```text
.
├── Package.swift
├── Sources
│   ├── App      # SwiftUI menu bar app, app state, confirmations, preferences
│   ├── CLI      # wir command parsing, snapshots, terminal rendering
│   └── Core     # domain models, discovery, parsing, detection, redaction, grouping, usage, termination
├── Tests
│   └── CoreTests
├── .github
│   └── workflows
├── README.md
├── CONTRIBUTING.md
├── SECURITY.md
└── LICENSE
```

## Architecture Guidelines

Keep shared behavior in `Sources/Core` unless it is truly UI-specific or CLI-specific.

- `Sources/App`: menu bar entry point, SwiftUI views, state, user confirmation flows, and app-only preferences.
- `Sources/CLI`: terminal command parsing and text rendering for `wir`.
- `Sources/Core`: domain models, discovery protocols and adapters, command parsing, detection rules, redaction, process grouping, project inference, process identity, OpenRouter usage, and termination policy.
- `Tests/CoreTests`: deterministic unit tests for core behavior.

Use protocols at system boundaries so discovery, termination, provider usage, and persistence can be tested without real user processes or real credentials.

Business rules do not belong in SwiftUI views or CLI formatting code. Detection logic belongs in `ProcessDetection.swift` and related domain types. Command parsing belongs in `CommandOutputParser.swift`. Termination decisions belong in `ProcessTermination.swift`.

## Build And Run

```sh
swift build
swift test
swift run what-is-running
swift run wir status
swift run wir watch --interval 15
```

The menu bar product is named `what-is-running`. The terminal companion product is named `wir`. Do not assume the repository folder name is an executable product.

## Discovery Work

Current discovery adapters:

- `ShellPortListenerDiscovery` runs `/usr/sbin/lsof -nP -iTCP -sTCP:LISTEN`.
- `ShellPortListenerDiscovery` enriches listener metadata with `/bin/ps -axo pid=,user=,lstart=,command=`.
- Process tree and child process metadata come from `/bin/ps -axo pid=,ppid=,user=,command=`.
- `ShellObservedProcessDiscovery` runs `/bin/ps -axo pid=,ppid=,user=,lstart=,command=`.

When changing discovery:

- Keep command execution behind `CommandRunning`.
- Parse command output in `CommandOutputParser`, not in views.
- Add or update tests with realistic but fake command examples.
- Preserve local-address filtering for loopback and all-interface listeners.
- Treat process command strings as sensitive until redacted.
- Keep partial failure behavior graceful where possible. Listener discovery should continue when metadata enrichment fails.

## Detection Work

Detection is intentionally explainable. Each signal should map to a short user-readable explanation.

When adding or changing a detection rule:

- Keep the rule isolated from UI and CLI code.
- Add tests for positive cases, negative cases, and redaction-sensitive cases.
- Avoid matching secrets or relying on secret values.
- Use `ProcessDetectionConfiguration` for user-configurable agent-tool behavior.
- Make sure listener-only, process-only, and grouped process views still behave sensibly.

## Termination Work

Termination must remain explicit and conservative.

Rules:

- Never terminate automatically.
- Never terminate processes owned by another user.
- Show the user what will be stopped before a menu bar termination action.
- Keep `SIGKILL` as the strongest option and require stronger confirmation language in UI.
- Prefer `SIGINT` or `SIGTERM` before `SIGKILL` in user-facing guidance.
- Do not write tests that kill real user processes. Use fakes and injected terminators.

Termination policy belongs in `TerminationPolicy` and `ProcessTerminationRequest`. System signaling belongs behind `ProcessTerminating`.

## OpenRouter Work

OpenRouter usage is optional. It is enabled only when `OPENROUTER_API_KEY` or `OPENROUTER_MANAGEMENT_API_KEY` is present in the process environment or a local `.env` file in the launch directory.

Requirements:

- Never log API keys.
- Never display API keys.
- Never include real API keys in diagnostics, tests, fixtures, screenshots, or examples.
- Keep provider network logic out of process discovery.
- Keep provider integrations optional and local-first.
- Prefer Keychain storage if the app later adds persistent credential UI.

## Security Standards

This app observes local process metadata. Treat that metadata as sensitive.

Requirements:

- Redact API keys, bearer tokens, basic auth values, credentials in URLs, passwords, secrets, and token-like values.
- Show environment variable names only when useful; never show environment variable values.
- Do not send process data off-device by default.
- Do not add analytics without explicit project discussion.
- Do not request elevated privileges casually.
- Do not add automatic killing.
- Document any new permission, entitlement, network call, credential storage behavior, or diagnostics export.

Sensitive patterns include names or values containing `KEY`, `TOKEN`, `SECRET`, `PASSWORD`, `CREDENTIAL`, bearer tokens, basic auth strings, and URLs with embedded credentials.

## Testing Standards

Testing is part of the implementation, not a cleanup step.

Expected coverage:

- Command-output parsing.
- Process classification and explanations.
- Redaction.
- Environment variable name extraction.
- Project directory inference.
- Process identity stability.
- Process grouping.
- Termination policy decisions.
- OpenRouter usage parsing and error behavior.
- CLI rendering behavior when formatting changes are meaningful.

Use Swift Testing through `swift test`. Keep tests deterministic and avoid real credentials, real provider calls, or real process termination.

## Swift Conventions

- Prefer value types for domain models.
- Use `async`/`await` for asynchronous work.
- Keep SwiftUI views small and declarative.
- Keep business logic out of SwiftUI views.
- Use dependency injection for services and adapters.
- Prefer explicit access control.
- Prefer descriptive names over abbreviations.
- Avoid force unwraps except in tests or truly impossible states.
- Avoid global mutable state.
- Treat warnings as meaningful.
- Keep concurrency boundaries clear and intentional.

When a type touches macOS process state, make side effects obvious in the type name and API.

## Documentation Standards

Update `README.md` when behavior, setup, CLI commands, OpenRouter configuration, permissions, or user-facing flows change.

Update `SECURITY.md` when a change affects process metadata handling, credentials, diagnostics, network behavior, permissions, or termination behavior.

Update `CONTRIBUTING.md` when development workflow, test expectations, or project conventions change.

## Dependency Policy

Prefer the Swift standard library and Apple frameworks.

Third-party dependencies must be actively maintained, reasonably small, compatible with open-source distribution, and justified by a clear project need. Avoid third-party dependencies for security-sensitive primitives unless they are well-established.

## Definition Of Done

A change is done when:

- Behavior is implemented.
- UI or CLI communicates it clearly.
- Errors are handled.
- Important logic is tested.
- Secrets remain redacted.
- Documentation is updated when user-visible behavior changes.
- `swift test` passes.
- The implementation fits the existing architecture.
