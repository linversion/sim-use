# 071 — apksim input, discovery, and Compose parity

| | |
| --- | --- |
| **Status** | Implemented subset; full parity not met |
| **Anchor date** | 2026-12-28 |

## Scope

Extend the opt-in apksim namespace with tap, text input, swipe, and live
instance discovery. Match the ordinary Android `ui` output on the same
Compose page, including the states after those actions. Keep the ordinary
ADB bridge and target selection unchanged.

## Contract to verify

- Android CLI documents instance-scoped `input` and a live marker in
  `instances`. Check their real outputs with two isolated instances started
  through CapDroid, including after one stops. Do not derive an app instance
  from an ADB serial, guess which instance a caller means, or retry input
  that may have reached the app.
- Read a real Compose tree on apksim and the same APK through the Android
  accessibility bridge. Match display configuration, app data and state.
  Preserve exposed semantic roles, text, tags, hierarchy, action state and
  coordinates in the shared UI output. A missing semantic field or a
  difference after an action is a verification result, not a passing match.
- Keep input operations and discovery separate from the existing Android
  transport. Reuse shared arguments and output contracts where the native
  operation has the same meaning.

## Verification plan

Use one Compose fixture with an editable field, labeled/tagged buttons, a
lazy scrolling list, and accessible state. Compare the default `ui` outline
and structured output before input and after tap, text and swipe. Verify
that every mutation was observed, not merely acknowledged. Verify the
instance list excludes stopped instances and never selects another target
on failure. Run the repository's `make test` on the final version.

## Decision and results

The apksim commands use the runtime root inherited by Android CLI. The
native instance listing has no JSON mode; its live-socket marker distinguishes
running instances from persisted directories. CapDroid launches appear in the
same listing when called with CapDroid's runtime root. sim-use does not derive
names from relay addresses or resolve an instance implicitly, even when only
one is running. The runtime exposes no generation token for a reused name.
The live list showed three CapDroid-launched instances. After one stopped, it
disappeared from the list and all five targeted verbs rejected its name. The
remaining app's outline, identified nodes and values stayed unchanged. The
stale screenshot request created no output file.

Tap and swipe send display-pixel input once. Selector taps match the shared
outline rules and use the visible portion of a virtual node when its bounds
extend outside the containing view. Readback retains the reported frame: the
ordinary Android bridge also reports Compose rows extending outside their
list bounds. Input checks the native IME state before dispatch. The runtime
can otherwise acknowledge text as fallback key events with no editor; that
acknowledgement is not treated as a confirmed editor commit. Unknown results
require a new read, not an automatic retry.

In a live comparison, the same Compose APK ran on a standard API 35 emulator
and CapDroid with Android CLI 1.1.17205650 / apksim API 37. Both displays were
1080 × 2340, 440 dpi, portrait, with the same font scale and initial data.
apksim takes integer-dp bar heights, so its top inset was 135 px rather than
136 px. Both readbacks agreed on the roles and IDs of the editor, submit
control and visible rows, the editor focus, the entered Unicode text and the
submitted text. A matched swipe changed the visible rows on both sides.

This was not full parity. The ordinary bridge reported collection metadata,
scrollability, and additional focus and long-click flags that the native
virtual nodes did not supply. The native hierarchy included View wrappers
and system-bar backgrounds that the accessibility service either omitted or
reported differently. `ui` keeps named native containers but does not invent
those missing flags. The ordinary emulator displayed a software keyboard,
which reduced the visible rows after focus; apksim's host IME did not draw
that window. Closing the ordinary keyboard did not make the visible-row sets
match. The slight inset difference and differing list offsets also
prevented pixel-identical readback. `ctl help` did not list a separate
accessibility-tree endpoint. These differences are not passing comparisons.
