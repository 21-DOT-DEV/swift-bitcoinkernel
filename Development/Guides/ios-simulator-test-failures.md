# iOS Simulator test failures

How intermittent iOS-Simulator failures in the `Tuist Apps` workflow (`tuist-apps.yml` — the GitHub Actions workflow that builds the two demo apps, `NodeApp` and `KernelApp`, and runs their test bundles on macOS and on the iOS Simulator) are read, verified, and handled today — plus the planned fixes (F1–F5) for the two modes current handling misses. Four failure modes have been observed that all surface as the same `** TEST EXECUTE FAILED **` + exit 65 — three process-death modes plus a test-logic contrast — and each demands a different response. Read this before theorizing about a red iOS row; pair it with [`ci.md`](ci.md) § "iOS Simulator launch-crash retry" and § "Intermittent failures".

Vocabulary used below:

- **test host / test runner**: the demo app process (`NodeApp` or `KernelApp`) on the simulator, into which the test bundle is injected. When the host process dies, `xcodebuild` relaunches it and resumes the suite where it left off; any test that was mid-flight at the kill is recorded as failed.
- **`.xcresult`**: Xcode's structured test record. The workflow uploads it as an artifact on every failing or cancelled test job — one artifact named `xcresult-<App>-<platform>` per matrix row, retained 14 days.
- **`testmanagerd`**: Apple's daemon that mediates between `xcodebuild` and the test host on the simulator. It can decide the host is unresponsive and terminate it.
- **`TestClock`**: a virtual clock (from the `Clocks` package) tests advance by hand, so scheduled delays cost no wall-clock time. `ManualClock`/`Gate` are the repo's own deterministic-time helpers, reworked into their event-driven form in PR #99.
- **executor**: the Swift runtime's task scheduler. Under CI load a task scheduled "now" can run seconds late — this is what makes virtual-clock suites still cost real wall time.
- **Tor**: the embedded anonymity-network proxy the apps can route connections through. Tests exercise `TorViewModel` (the retry/backoff state machine) against a fake session, not real Tor.
- **`simctl`**: the command-line tool that controls the iOS Simulator (`xcrun simctl …`).
- **`DIAG`**: the apps' built-in diagnostic logging (`NodeDiagnostics.snapshot`) — file-descriptor and thread counts emitted around Tor/node start.
- **`◇` / `✔` / `✘`**: Swift Testing's console markers — test or suite started / passed / recorded an issue. Their presence in a log proves tests ran; that fact is load-bearing in the retry guard below.

## Failure taxonomy

| # | Failure mode | Log signature | `.xcresult` verdict | Safe to retry? | Handling today |
|---|--------------|---------------|---------------------|----------------|----------------|
| A | Launch-phase crash | `Early unexpected exit` … `test runner crashed before establishing connection` | 0 tests ran | Yes — nothing ran, nothing to mask | Retried up to 5× by the loop in `tuist-apps.yml` |
| B | Launch-phase IPC death | `Error Domain=NSMachErrorDomain Code=-308 "(ipc/mig) server died"` during `Launching <App>Tests` | 0 tests ran | Yes — same argument as A | Fails fast — the signature is not in the retry gate |
| C | Mid-suite host termination | `Restarting after unexpected exit, crash, or test timeout`; multi-minute silence before it | `Test crashed with signal term.` on the interrupted test only | **No — a real hang looks identical** | Fails fast — the termination sender is not yet identified |
| D | Test-logic flake | `✘ … recorded an issue` (an assertion, not a process death) | assertion failure text | No | Closed by PR #99 (kept as lineage) |

### Mode A — launch-phase crash (handled)

Covered by [`ci.md`](ci.md) § "iOS Simulator launch-crash retry": the test host segfaults inside Apple's own `UIApplicationMain` preparation (`EXC_BAD_ACCESS` in `CFBundleGetIdentifier`/`_UIKitUserDefaults`) before any of our code runs. The retry loop re-invokes `xcodebuild test-without-building` (no rebuild), up to 5 attempts on iOS rows, gated on that exact signature. Do not broaden this entry — it is the reference behavior.

### Mode B — launch-phase IPC death (retry gap)

Observed: run `46338939683` (2026-11-30, branch `006-VENDIR-MIGRATION-T012`, `NodeApp (ios)` only — the other three matrix rows passed, including `KernelApp (ios)` on the same runner image).

`xcodebuild` spent ~63 s in the `Launching NodeAppTests` step (`operation_duration_ms = 62695`, worker `IDELaunchiPhoneSimulatorLauncher`, device `iPhone19,4`, iOS 27.2 `24B91016s`) and the Mach IPC channel to the launch service died: `Error Domain=NSMachErrorDomain Code=-308 "(ipc/mig) server died"`. Zero tests executed. The retry gate (`tuist-apps.yml`, the `grep -qE "Early unexpected exit|test runner crashed before establishing connection"` line) did not match, so the job printed `not the launch-crash flake; not retrying` and failed on attempt 1/5.

This is the same safety class as Mode A — the failure happened *before* the host could run a single test, so a retry cannot mask anything. The signature is simply missing from the gate.

### Mode C — mid-suite host termination (SIGTERM)

Observed: run `46199200168` (2026-11-28, `main` @ `95348a1e`). **Both** iOS rows died the same way, minutes apart:

- `NodeApp (ios)`: `TorViewModelRaceTests/autoRetryUsesInjectedSchedule()` interrupted — final tally 389 passed / 1 failed / 1 skipped.
- `KernelApp (ios)`: `KernelAppViewModelTorTests/stopDuringWaitCancelsObserver()` interrupted — 130 passed / 1 failed / 1 skipped.

What the `.xcresult` says: each interrupted test carries `failureText: "Test crashed with signal term."` — SIGTERM, a *delivered termination*, not a crash (no `EXC_*`, no crash report frames anywhere in the record). The restarted host re-ran the remainder of the suite **fully green** (`TorViewModel race conditions` passed after 63.9 s on the relaunch); the only recorded failure is the test that was mid-flight when the host died.

Timeline evidence (NodeApp): the test logged `[Tor] Scheduling Tor retry #1 in 0s` at 23:08:25, then the app produced **no output for ~4.5 minutes**; `xcodebuild` declared `Restarting after unexpected exit…` only at ~23:12:52 when a new host process (PID 32619 → 40550) came up. KernelApp shows the same shape: last app log at 23:07:31 (`Tor bootstrapped — SOCKS: 127.0.0.1:9050` plus a `DIAG` probe — the apps' fd/thread diagnostic logging), restart detected ~23:13:12 — a ~5.7 minute gap.

Load evidence: on the *relaunched* NodeApp run, a retry scheduled "in 0s" fired **24 real seconds** later. The suites run on virtual `TestClock`s — the wall time comes from each `clock.advance`/`awaitSettled` round-trip queueing on a starved executor. The Tor suite that passed on relaunch needed 63.9 s of wall time for ~160 ms of virtual work.

What is proven vs. unproven:

- **Proven**: the host process was terminated mid-test by SIGTERM after producing no output for minutes, and the only recorded failure is the test that was mid-flight — the verdict is the process interruption, not an assertion.
- **Unproven**: who sent the SIGTERM, and whether the silence before it was an externally starved-but-healthy process or a genuine hang in our code. Candidates are `testmanagerd`'s unresponsive-host detection (the silence window is consistent with it), host-level memory pressure on the runner, and the runner-image/CoreSimulator regression in the watch item below. A SIGTERM leaves no crash report, and the uploaded artifacts don't capture simulator- or host-level logs — that is exactly what fix F2 addresses.

Why this mode is not retryable by signature: a genuine deadlock in our code — say a `TestClock` advancement that never returns under load — produces the *same* signature (silent process → watchdog kill → `signal term` on the in-flight test). Retrying it would intermittently mask a real bug, which is precisely what the fail-fast gate exists to prevent. Prevention must come from identifying the killer (F3) or shrinking the kill-window (F4), not from absorbing the failure.

### Mode D — test-logic flake (lineage, closed)

Observed: run `43583310533` (2026-11-14, pre-PR-#99): `NodeRunWatchTests.timedOutPeerAnswerIsNoEvidence()` failed the assertion `clock.test.now.offset <= .seconds(52)` — a real expectation failure (virtual time advanced past the bound while an answer still cost real executor time), not a process death. PR #99's event-driven `ManualClock`/`Gate` rework was built to eliminate exactly this class. Listed so the taxonomy shows the contrast: a red row with an `✘ recorded an issue` line is a test-logic problem and is investigated as a bug, not an infrastructure flake.

## Verifying a failure independently

All commands run from the repo root; `gh` authenticated against `21-DOT-DEV/swift-bitcoinkernel`.

1. **Which rows failed and on which runner image:**

   ```bash
   gh run view <RUN_ID> --json jobs --jq '.jobs[] | "\(.name): \(.conclusion)"'
   gh run view <RUN_ID> --log | grep "Version: 2026" | sort -u   # image version
   ```

   The second version printed per job is the runner image (the first is the provisioner's). Correlate against the watch item below before blaming code.

2. **Which signature — grep the failed job log:**

   ```bash
   gh run view <RUN_ID> --log-failed > /tmp/fail.log
   grep -nE "server died|Early unexpected exit|Restarting after unexpected|recorded an issue|Failing tests" /tmp/fail.log
   ```

   - `server died` or launch-worker errors with no `◇ … started` markers → Mode B.
   - `Restarting after unexpected exit` after tests had begun → Mode C.
   - `✘ … recorded an issue` → Mode D (a real assertion — treat as a bug).

3. **The authoritative verdict — download the `.xcresult`:**

   ```bash
   gh api repos/21-DOT-DEV/swift-bitcoinkernel/actions/runs/<RUN_ID>/artifacts \
     --jq '.artifacts[] | select(.expired == false) | .name'
   gh run download <RUN_ID> -n xcresult-<App>-ios -D /tmp/xcr
   xcrun xcresulttool get test-results summary --path /tmp/xcr/<App>-ios-attempt-1.xcresult
   ```

   `testFailures[].failureText` distinguishes `Test crashed with signal term.` (the host process was terminated — the sender is unresolved, see Mode C) from an expectation failure. Artifacts are kept 14 days — pull them promptly.

4. **Timing forensics in the log:** the app's own `os_log` lines carry real timestamps (`NodeApp[32619:…]`, `KernelApp[18351:…]`). A PID change between consecutive app log lines marks the termination/relaunch boundary. The workflow logs flush in batches — trust the in-line timestamps, not the surrounding `xcodebuild` line times (see the `tuist-apps.yml` comment about the 2026-08-20 skew).

## Evidence so far

| Run | Date | Branch / commit | Row(s) failed | Runner image | Signature | Disposition |
|-----|------|-----------------|---------------|--------------|-----------|-------------|
| 43583310533 | 11-14 | `main` `d75a2ca` | NodeApp (ios) | — | `✘ clock.test.now.offset <= .seconds(52)` | Mode D — fixed by #99 |
| 45142836678 | 11-23 | `main` `86a6e1d` (#99 merge) | — green | `20261104.0337.1` | — | Baseline green |
| 45333068169 | 11-24 | `main` `fe344ee` | — green | `20261104.0337.1` | — | Green |
| 46199200168 | 11-28 | `main` `95348a1e` | NodeApp + KernelApp (ios) | `20261123.0387.2` | `signal term` mid-suite | **Mode C** |
| 46237078537 | 11-29 | `main` `cc5e6f7` | — green | `20261123.0387.2` | — | Green on same image |
| 46338939683 | 11-30 | `006-VENDIR…` `37e047f` | NodeApp (ios) | `20261123.0387.2` | `NSMachErrorDomain -308` at launch | **Mode B** |
| 46345440146 | 11-30 | `main` `4d04130` | — green | `20261123.0387.2` | — | Green on same image |

Reading: image `20261123.0387.2` produced both new failure modes in three days but also passes — the failures are nondeterministic on it. Between the last green (`45333068169` @ `fe344ee`) and the first red, exactly one commit landed: `95348a1` (`docs(vendir)` #102), which touches no code in either failed test's path.

### Watch item — runner-images#15374

[actions/runner-images#15374](https://github.com/actions/runner-images/issues/15374) (open) tracks a regression on the `xcode-27-arm64` image starting with `20261119.0378` — macOS 27.2 plus the Xcode 27.3 beta, which installs a newer CoreSimulator shared by every Xcode on the machine. Reported symptoms: simulator test launch failures and runtime loss mid-run, varying error-to-error, exit 65. That issue's failures were on downloaded 26.x runtimes while ours run the built-in iOS 27.2 sim, so treat this as circumstantial — but record the image version on every future iOS failure (verification step 1) so the correlation strengthens or dies on evidence.

## Planned fixes — sequenced

The handling rows above describe today; these are the changes planned for the two modes today's handling misses (B and C). Each is independently shippable and ordered by safety.

### F1 — Widen the launch-retry gate to Mode B (now, safe)

Where: `tuist-apps.yml`, the `Test ${{ matrix.app }}` step's retry loop; and `ci.md` § "iOS Simulator launch-crash retry" plus `.github/AGENTS.md`-adjacent notes per the maintenance rules.

Current gate:

```bash
if ! grep -qE "Early unexpected exit|test runner crashed before establishing connection" "$LOG"; then
  echo "::error::$SCHEME ($PLATFORM) failed — not the launch-crash flake; not retrying"
  exit "$rc"
fi
```

Sketch — add the launch-death signature class AND a no-tests-ran guard:

```bash
LAUNCH_DEATH="Early unexpected exit|test runner crashed before establishing connection|server died|launchd failed to respond|Unable to boot the Simulator"
if grep -qE "$LAUNCH_DEATH" "$LOG" \
   && ! grep -qE "Test Suite '.*' started|◇ .* started" "$LOG"; then
  : retryable — a launch death runs zero tests, so a retry masks nothing
else
  fail fast
fi
```

The `!` guard is the safety argument made executable: a mid-suite run always contains test-start markers, so even a coincidental signature match cannot trigger a retry that could hide a real result. Bare `server died` is intentionally wide — the same `-308` arrives spelled two ways in one log (`Error Domain=NSMachErrorDomain Code=-308 "(ipc/mig) server died"` and `Mach error -308 - (ipc/mig) server died`, the form the upstream issue reports) and can appear mid-run, so the guard, not the signature, is what keeps this safe. The remaining alternations cover the `launchd_sim` boot-failure family from the same CoreSimulator instability class (upstream issue). Consider `xcrun simctl shutdown all` between retry attempts as cheap CoreSimulator reset hygiene (cost: a few seconds per retry; benefit: a poisoned sim service doesn't carry across attempts).

This is *widening*, not weakening, the gate — `.github/AGENTS.md`'s rule against weakening retry gates targets masking real failures; a zero-tests-ran retry cannot mask. Add a row to this guide's taxonomy if a new signature lands.

### F2 — Capture provenance for the next SIGTERM (now, safe)

Where: `tuist-apps.yml`'s `Upload test results` step (or a step immediately before it, `if: (failure() || cancelled())`) **and `flake-hunt.yml`** — its `always()` artifact step uploads the same `${{ runner.temp }}/xcresults` directory, so the capture must exist there too or hunt failures (F3) will arrive without it.

Today a `signal term` verdict leaves no forensic trail — the `.xcresult` records the kill, not the killer. On failure only, copy host-side evidence into the artifact directory before upload:

```bash
find ~/Library/Logs/DiagnosticReports -name "*.ips" -newermt "-30 minutes" \
  -exec cp {} "$RUNNER_TEMP/xcresults/" \; 2>/dev/null || true
xcrun simctl spawn booted log show --last 10m --style compact \
  --predicate 'process == "testmanagerd" OR eventMessage CONTAINS "NodeApp" OR eventMessage CONTAINS "KernelApp"' \
  > "$RUNNER_TEMP/xcresults/simlog.txt" 2>/dev/null || true
```

(A 10-minute window keeps the artifact small; `|| true` keeps artifact collection from failing the upload.) The sim log answers the open question directly — a `testmanagerd` unresponsive-host kill and a low-memory kill (jetsam — iOS terminating a process under memory pressure) look different in it. Keep `-collect-test-diagnostics never`: that flag opts out of the 600-second sysdiagnose pull, not this targeted capture.

### F3 — Hunt the Mode C flake (investigation, before any test-design work)

Per `ci.md` § "Intermittent failures" — reach for `flake-hunt.yml` before theorizing. It repeats one test bundle N times on the same `xcode-27` runner class where load flakes actually appear:

```bash
gh workflow run flake-hunt.yml -f app=NodeApp  -f platform=ios -f iterations=100 -f tests="NodeAppTests/TorViewModelRaceTests"
gh workflow run flake-hunt.yml -f app=KernelApp -f platform=ios -f iterations=100 -f tests="KernelAppTests/KernelAppViewModelTorTests"
```

Run each twice: once scoped to the Tor suites as above (short iterations → more per timeout), once on the whole bundle (the real CI conditions — the kill may need the surrounding suite's load). Leave `stop_early` off to measure a rate, not just presence. Per `ci.md`'s arithmetic, at a ~1-in-30 true rate, 50 clean iterations give ~82% confidence of absence and 100 give ~97%; fewer iterations say correspondingly less. Any F2 captures attached to hunt failures settle the killer.

### F4 — Reduce the Tor suites' real-executor exposure (conditional on F3)

Only if F3/F2 show starvation-driven terminations. The seams already exist:

- `TorViewModel` takes an injected `clock:` — the backoff already runs on `TestClock` in tests. The live real-time legs are the `clock.advance` ↔ `awaitSettled` round-trips each retry costs on a starved executor, and `KernelAppViewModel`'s wait-for-Tor poll; `TorViewModel.waitUntilReady`'s real `Task.sleep(.milliseconds(200))` poll (`Projects/Sources/Shared/TorViewModel.swift:279`) is defined but has no call sites today, so it is a latent leg, not a current one.
- `KernelAppViewModelTorTests` already shares one `TestClock` between the Tor retry clock and the `KernelAppViewModel` wait-poll; `NodeApp` side may reuse the `ManualClock`/`Gate` machinery from PR #99 (`Projects/Sources/SharedTests/`) if `TestClock`'s advance↔settle round-trips prove to be the starvation surface.
- The exposed window is suite wall-time (63.9 s green on relaunch for ~160 ms of virtual work); shrinking real executor round-trips shrinks the window where a watchdog can act — it cannot remove launch-phase deaths (Mode B is orthogonal, handled by F1).

### F5 — Track the upstream regression (watch item)

Monitor `actions/runner-images#15374`. `runs-on: xcode-27` floats — there is no way to pin `20261104.0337.1`, and per the workflow's own comments the escape from an unstable preview image is the iOS-27 compile fence, not a repin. If the issue lands a fix and Mode C stops appearing on newer images, close it as upstream-confirmed.

## Explicit non-fixes

- **Retrying mid-suite `signal term` on signature** — masks real nondeterministic deadlocks; see Mode C.
- **`xcodebuild -retry-tests-on-failure`** — banned by `ci.md`; it re-runs failed tests and hides exactly what `flake-hunt.yml` measures.
- **Raising the launch-retry `MAX`** — irrelevant to B/C; A already retries 5×.
- **Pinning the runner image** — GitHub provides no such control for `runs-on:`.
- **`--no-parallel` / `.serialized` on the Tor suites** — the kills are process-level terminations, not intra-suite races; serialization lengthens wall time and *enlarges* the kill-window.

## Maintenance

- When a new failure signature appears on an iOS row, classify it against the taxonomy, verify with the recipe above, and add a row + section here. A signature that can't be classified is investigated as a bug, not absorbed into a retry gate.
- F1/F2 changes must update `ci.md`'s retry section and respect `.github/AGENTS.md` (no ad-hoc retry loops outside the deliberate `test-without-building` exception; fetch-only steps stay on `retry-on-fetch-flake`).
- `.xcresult` artifacts live 14 days. When a Mode C failure appears, pull artifacts immediately and add the row to the evidence table before expiry.
