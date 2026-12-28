# 071 — Read an apksim instance: Action log

## Outcome

`ApksimCommand` registers `ui` and `screenshot` under a separate namespace in
both CLI builds. `ApksimReader` runs Android CLI with the requested name and
a deadline, without ADB discovery or a daemon. `ApksimViewDump` converts the
native view tree to Android `ElementNode` records and uses the shared outline
renderer. The reader rejects an incomplete PNG before replacing a file.

Clickability appears in the outline as view state, not as a sim-use input
capability. The normalized raw tree also retains hidden nodes and their
visibility flags. The read-only outline does not offer an ADB scroll command
or publish a snapshot for aliases. This describes the initial read-only
implementation; see [the input and Compose amendment](002-input-and-compose-parity.md)
for the expanded backend and readback limits.

## Verification

- On Android CLI 1.1.17205650 / API 37, run `sim-use apksim ui --instance NAME
  --json` and `sim-use apksim screenshot --instance NAME` against the phone
  and tablet profiles of an Android View app. The outputs showed different
  titles and 1080 × 2400 and 2560 × 1600 screens. The phone PNG matched the
  native screenshot byte for byte. The clickable button occupied
  `(20,122 1040x126)`; the outline excluded the invisible note and marked the
  reserved button as disabled.
- Stop the phone instance. `ui` and `screenshot` reject its name instead of
  selecting the tablet. The failed screenshot does not change an existing
  output file. The tablet still renders in text mode.
- Run `ApksimReadTests` and `AndroidMoreBelowTests` with Swift Testing against
  the Android-only graph: 17 tests passed. Deliberately accepting an ADB relay
  address, ignoring view visibility, and dropping the PNG end-marker check
  made the three new tests fail before the code was restored.

## Verification limits

The live checks use Android Views, not a claim of complete Compose or system UI
semantics. The normal iOS and ADB E2E runners do not drive this backend.

## Boundary

The launcher owns each instance name and run environment. The reader resolves
that name on every command and keeps no endpoint or alias for a later command.
A name deliberately reused by the launcher addresses the new instance; choose
unique names if callers must be able to recognize an expired selection.
