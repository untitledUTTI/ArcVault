# ArcVault Workspace Agent Rules

## Flutter CLI Execution on Windows (`mobile_flutter/`)

- When running `flutter analyze` or `flutter test` in `mobile_flutter/` on Windows, run directly with `BypassSandbox: true` instead of Standard Sandbox Mode, because the Windows sandbox blocks access to the external Flutter SDK and `Pub\Cache`, causing `flutter` to hang with an empty log.
- Always pass `--no-pub` (e.g., `cd mobile_flutter; flutter analyze --no-pub`, `cd mobile_flutter; flutter test --no-pub`) unless package resolution is explicitly needed.
- Always set `NotificationTimeoutSeconds` (e.g., `30`–`60`) when running `flutter` commands so long-running or stalled processes are caught promptly.
- Keep `BypassSandbox: true` strictly scoped to `flutter` commands; run all other preparation, search, Node/Vitest, and TypeScript checks in Standard Sandbox Mode (`BypassSandbox: false`).
