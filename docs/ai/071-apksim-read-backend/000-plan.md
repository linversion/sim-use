# 071 — Read an apksim instance: Plan

| | |
| --- | --- |
| **Status** | Implemented |
| **Anchor date** | 2026-12-28 |
| **Related** | [012 — Android bridge endpoint discovery](../012-android-bridge-discovery/000-plan.md) |

> Updated 2026-12-28: The read-only scope below describes the first slice.
> [The input and Compose amendment](002-input-and-compose-parity.md) extends it.

## Background

Android CLI apksim can read the application's own views and capture its
screen. It does not implement all of the ADB commands that the sim-use
Android accessibility bridge needs. An ADB relay serial identifies the
relay, not the app instance.

## Goals

- Add an opt-in `sim-use apksim` namespace with `ui` and `screenshot`.
- Require the exact running instance name in both commands. Use the caller's
  Android CLI environment without looking for an ADB device or choosing a
  default instance.
- Convert apksim view geometry and state to the existing Android UI output
  and capture a native PNG. Refuse missing instances and unusable results.

## Non-goals

Do not change the Android bridge or add device discovery, lifecycle control,
input, or video. An external launcher must supply the actual app instance
name and run environment; this feature does not discover them from a relay.

## Design

The commands live beside the Android commands, without opening an ADB
connection, starting a daemon, or writing the alias cache. Read the native
`ctl INSTANCE dump-views` reply and reuse the Android outline renderer.
Capture a PNG from the same named instance and validate it before publishing
it to a file or to stdout.

## Alternatives & decisions

| Decision | Options considered | Chosen because |
| --- | --- | --- |
| Routing | Explicit namespace or top-level device heuristics | The namespace cannot send an apksim alias to an ADB input command. |
| Target | Exact named endpoint or relay discovery | Android CLI resolves the instance in the caller's environment. It can reject missing targets without guessing. |
| Schema | Existing Android result or a new platform schema | Clients keep the same outline, entries and pixel frames. |

## Verification plan

- Test the conversion against captured native responses and check fixture
  labels, resource IDs, states and frames in the result.
- Exercise both commands against disposable instances. Compare native
  screenshot dimensions and app content, keep the two targets distinct,
  then stop one and check that its name fails rather than falling back.
- Run the package tests and check the host builds in CI. The ADB and iOS
  device runners do not exercise this namespace.

## Amendments

- Updated 2026-12-28: Extend the namespace to input and live discovery and verify Compose parity — see [002-input-and-compose-parity.md](002-input-and-compose-parity.md).
