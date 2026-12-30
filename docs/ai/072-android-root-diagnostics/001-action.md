# 072 — Android root diagnostics: Action log

## Outcome

`ActionRouter` reports the reason and elapsed time in the existing `error`
field. The APK is version 27 (`0.16.3`). Protocol 2, the two-second wait
for the slot and the five-second query limit did not change. `BridgeError`
keeps a supplied message. If an older bridge omits it, the client reports
that the bridge gave no details. It does not infer a timeout or send another
request.

## Verification

- `./gradlew --no-daemon testDebugUnitTest` and `:app:testReleaseUnitTest` in
  `bridge`: 66 tests passed in each variant. The four root failures returned
  HTTP 504, `root_window_timeout` and a timed message. The tests also cover
  an exception after the root was read, shutdown and the input and paste paths.
- `scripts/check-protocol-parity.sh`, `scripts/build-bridge.sh`, `make build`
  and `make test` passed. The Swift client tests use 504 replies with a
  message, no message and a blank message. Each request ran once.
- `make e2e-changed`: all 38 tests in 11 Android suites passed on an API 33
  emulator. The same client could also read the screen with bridge `0.16.1`.

On that emulator, open the debug Playground, change its screen and suspend
only the Playground process for ten seconds. Run two `sim-use ui --json
--no-raw` commands in parallel without the daemon. Both reported
`root_window_timeout`:

| Reason | Elapsed time |
| --- | ---: |
| Timed out waiting for a root query slot | 2027 ms |
| Root query timed out | 5062 ms |

The next read after the Playground resumed returned five entries. The
no-root and exception cases were verified with the JVM tests, not by
forcing an Android framework exception on a device.
