# ArcVault Workspace Agent Rules

## Flutter CLI Execution on Windows (`mobile_flutter/`)

- When running `flutter analyze` or `flutter test` in `mobile_flutter/` on Windows, run directly with `BypassSandbox: true` instead of Standard Sandbox Mode, because the Windows sandbox blocks access to the external Flutter SDK and `Pub\Cache`, causing `flutter` to hang with an empty log.
- Always pass `--no-pub` (e.g., `cd mobile_flutter; flutter analyze --no-pub`, `cd mobile_flutter; flutter test --no-pub`) unless package resolution is explicitly needed.
- Always set `NotificationTimeoutSeconds` (e.g., `30`–`60`) when running `flutter` commands so long-running or stalled processes are caught promptly.
- Keep `BypassSandbox: true` strictly scoped to `flutter` commands; run all other preparation, search, Node/Vitest, and TypeScript checks in Standard Sandbox Mode (`BypassSandbox: false`).

## Workspace Search on Windows (Avoid Empty-Log Hangs)

- Never run `Get-ChildItem -Recurse` from the workspace root and filter afterwards with `Where-Object`, because PowerShell descends into `node_modules/`, `src-tauri/target/`, `mobile_flutter/build/`, `.dart_tool/`, and `.git/` first and hangs with an empty log.
- Avoid piping `Get-ChildItem -Recurse` into PowerShell `Select-String` for multi-directory or non-ASCII (e.g. Chinese) searches, especially when directories contain mixed files or binary assets.
- Prefer a single-pass inline `node -e` walker using `fs.readdirSync(..., { withFileTypes: true })` that prunes `node_modules`, `dist`, `build`, `.dart_tool`, `target`, and `.git` *before* recursing, checks only text extensions, and uses `\uXXXX` escapes when matching non-ASCII text in PowerShell command lines.
- Set `NotificationTimeoutSeconds` (e.g., `20`–`30`) on any broad workspace search command so stalls are surfaced quickly.

## Product Branding

- The official product name is `ArcVault · 文溯` (Chinese short name: `文溯`, English: `ArcVault`). Do not use the retired name `穹档` in UI strings, docs, manifests, or tests.
