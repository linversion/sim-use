# 072 — Diagnose Android accessibility reads: Plan

| | |
| --- | --- |
| **Status** | Implemented, see [verification](001-action.md) |
| **Anchor date** | 2026-12-30 |
| **Related** | [Android bridge discovery](../012-android-bridge-discovery/000-plan.md), [Android input focus](../015-android-type-focus-wait/000-investigation.md) |

## Background

`Bridge error (root_window_timeout): unknown` does not tell the caller
whether Android ran a root query. A later read can fail for a different
reason. The caller needs the result of the original attempt, not a second
read or a device log.

## Goals

- Keep HTTP 504 and `root_window_timeout` for all four root failures.
- Report the reason and elapsed milliseconds without screen data.
- Do not change the time limits, retry policy or device state.

## Design

`ActionRouter` measures from before it waits for the single query slot.
Report a slot timeout, no root after the fallback, a query timeout, or an
internal query failure. The query includes the fallback. Its timeout is
not evidence that a specific Android call blocked or the screen was locked.
Use the same result for tree, input and paste requests that need a root.
Keep failures during tree construction separate from root failures.

## Alternatives and decisions

| Decision | Alternative | Reason |
| --- | --- | --- |
| Use the optional `error` string | New codes or fields | Existing clients already display this string. Protocol 2 still applies. |
| Use fixed reasons and a monotonic duration | Forward the exception | An exception can include text from the screen. |
| Say when a bridge omitted the detail | Infer the cause from the code | Older bridges use the same code even when no timeout occurred. |

## Verification plan

Exercise the four root outcomes through the JVM router tests. Check Swift
with and without a message in a 504 reply. Run the protocol parity check,
`make test` and the Android suites from `make e2e-changed`. Check a failed
read on an emulator as well as a successful read.
