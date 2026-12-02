# Demo app guide

Detailed operational notes for the Tuist-managed demo apps. Read the concise rules in [`Projects/AGENTS.md`](../../Projects/AGENTS.md) first; use this guide when changing workspace structure, test infrastructure, resources, entitlements, or Tor behavior.

## Command details

- Generate workspace: `swift package --disable-sandbox tuist generate -p Projects/ --no-open`
- Build an app locally: `swift package --disable-sandbox tuist build <NodeApp|KernelApp> -p Projects/ --platform <macos|ios>`
- Test an app locally: `swift package --disable-sandbox tuist test <NodeApp|KernelApp> -p Projects/ --platform <macos|ios>`
- Test everything locally on macOS: `swift package --disable-sandbox tuist test Bitcoin-Workspace -p Projects/ --platform macos`

If `tuist test` reports "the scheme's test action has no tests to run", or `xcodebuild test-without-building` says the scheme "is not currently configured", re-run:

```bash
swift package --disable-sandbox tuist generate -p Projects/ --no-open
```

from the repository root. This was observed to restore the scheme's `TestableReference` entries after `tuist test` produced an empty test action. Then use the CI `xcodebuild` path below.

## What CI runs

[`tuist-apps.yml`](../../.github/workflows/tuist-apps.yml) runs `tuist generate`, wrapped in `retry-on-fetch-flake` under `TUIST_CLONED_SOURCE_PACKAGES_DIR`, then invokes `xcodebuild` directly on the generated workspace. CI uses `build-for-testing` followed by `test-without-building` for each app and platform. The split lets the iOS launch-crash retry re-run tests without recompiling.

CI uses `xcodebuild` rather than `tuist xcodebuild` because the `swift package tuist …` plugin cannot forward xcodebuild's single-dash flags: SwiftPM's parser reads `-workspace` and `-scheme` as short-flag clusters, and the `-c` inside grabs the next value.

Reproduce a CI build locally:

```bash
TUIST_CLONED_SOURCE_PACKAGES_DIR="$(pwd)/.derivedData/SourcePackages" \
  swift package --disable-sandbox tuist generate -p Projects/ --no-open

xcodebuild build-for-testing \
  -skipMacroValidation -skipPackagePluginValidation \
  -workspace Projects/Bitcoin.xcworkspace \
  -scheme <NodeApp|KernelApp> \
  -destination 'platform=macOS' \
  -derivedDataPath .derivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO

xcodebuild test-without-building \
  -skipMacroValidation -skipPackagePluginValidation \
  -workspace Projects/Bitcoin.xcworkspace \
  -scheme <NodeApp|KernelApp> \
  -destination 'platform=macOS' \
  -derivedDataPath .derivedData \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
```

`TUIST_CLONED_SOURCE_PACKAGES_DIR` must be absolute and must name the `SourcePackages` child of the recipe's `-derivedDataPath` — `.derivedData/SourcePackages` when `-derivedDataPath` is `.derivedData`. If it is unset, generate is unpinned. If it is set to another non-empty location, generate is still pinned, but the build does not read those warmed clones and resolves them again.

## Repo-root `Tuist.swift` and the package-clone pin

`Tuist.swift` sits at the repository root, not beside `Project.swift`. Tuist's root locator treats `Tuist.swift` as a root marker, as are `Tuist/` and `.git`; a copy inside `Projects/` would relocate the project root and every root-relative lookup to `Projects/`.

Its one job is `generationOptions.additionalPackageResolutionArguments`:

- `-scmProvider system` — puts the internal resolve's clones on the git that reads the CI `~/.gitconfig` authorization header
- `-clonedSourcePackagesDirPath <dir>` — chooses the package-checkout directory
- `-disablePackageRepositoryCache` — avoids the shared package repository cache

These arguments pass through to the `xcodebuild -resolvePackageDependencies` call that `tuist generate` runs internally for `Project.swift`'s remote packages. No `tuist generate` flag or workflow step can otherwise reach that call (tuist/tuist#8099).

The arguments apply only when `TUIST_CLONED_SOURCE_PACKAGES_DIR` is set and non-empty. `TUIST_*` is the prefix Tuist forwards to manifest evaluation, so an unprefixed variable is invisible to `Tuist.swift` and `Environment.clonedSourcePackagesDir` reads nothing.

CI's generate steps in `tuist-apps.yml` and `flake-hunt.yml` export it as the absolute `$DERIVED_DATA/SourcePackages`. The workspace remote graph fetches once inside the retried generate step, and the builds' `-derivedDataPath` reads it warm instead of re-cloning. This avoids the default-DerivedData split described in tuist/tuist#2712.

A local `tuist generate` without the variable stays unpinned: it resolves into Xcode's default DerivedData, which a local Xcode open actually reuses, and pays no extra re-clone. Exporting it locally changes where generate writes: clones land under the named directory instead of `~/Library/Developer/Xcode/DerivedData`.

If a green CI run's `Verify pinned clones` step warns that `checkouts/` is empty, the pin stopped applying and builds are re-fetching the graph without retry protection. Investigate before the next fetch flake hits.

## Direct-product dependency model

Every Tuist target depends directly on SPM products (`Bitcoin`, `BitcoinKernel`, `Tor`). There are intentionally no intermediate static-framework wrappers. This keeps the project simple, build times fast, and avoids the symbol-visibility fights that come with re-exporting C++ types through a Swift framework.

## Shared source and test compilation

Both `NodeApp` and `KernelApp` declare `buildableFolders: ["Sources/<App>", "Sources/Shared"]` in `Project.swift`. These are Xcode-synchronized folders, so these shared files are compiled into each app's binary:

- `TorViewModel.swift` — Tor lifecycle view model
- `TorStatusView.swift` — SwiftUI status view
- `URLSessionConfiguration+Tor.swift` — `URLSession` over Tor helper
- `NodeDiagnostics.swift` — node-diagnostics utility
- `KeepScreenAwake.swift` — cross-platform screen/display sleep controller
- `WithHardTimeout.swift` — hard timeout helper for uncancellable in-process calls

Tests follow the same pattern with `Sources/SharedTests`, including `FakeTorSession`, `SessionFactory`, `Gate`, `WaitFor`, `ManualClock`, `VolatileDefaults`, and their focused test files.

### SharedTests must use per-bundle flags, never `canImport`

Files under `Sources/SharedTests/` compile into both test bundles and pick the app module with `#if NODEAPP_TESTS / #elseif KERNELAPP_TESTS` around the `@testable import`. `Project.swift` defines those flags in each test target's `base` settings, next to the apps' `Xcode` flag.

`canImport` cannot discriminate here: every target's `-I` path includes the workspace's shared products directory. Once `NodeApp` has been built into a derived-data folder, `NodeApp.swiftmodule` is visible to `KernelAppTests` too. `canImport(NodeApp)` would evaluate true there, the file would import the wrong module, and the scan would fail with `Unable to resolve module dependency: 'bitcoind'` because that target has no `bitcoind` module map.

New `SharedTests` files that `@testable import` an app module must use the flags. A file landing in a bundle with neither defined fails fast through `#error`. Foundation-only helpers such as `VolatileDefaults.swift` do not import an app module and do not need the discriminator.

`KernelAppTests` additionally reaches up to two files in the package's own test helpers:

```text
../Tests/BitcoinKernelTests/Support/KernelSerialization.swift
../Tests/BitcoinKernelTests/Support/AsyncSemaphore.swift
```

They are explicit paths rather than a wildcard because that folder also holds `MockBlockSource.swift`, which would collide with this bundle's own mock.

### Waiting in tests

`WaitFor` polls the real clock and currently has zero callers.

- For a wait on something a `Clock` drives, inject `ManualClock` from `SharedTests`. Its `advance` resumes due sleepers synchronously, so virtual waits cost no per-suspension hops.
- `TestClock`'s `megaYield` cost starved these suites on loaded runners. It remains only in the suites still using it: `TorViewModelRaceTests` and `KernelAppViewModelTorTests`.
- For a wait on an event the code under test can signal, use `Gate`. It orders the step on the event itself with no poll window.
- `waitFor` is the escape hatch for waits no event can describe; see the note at the top of `WaitFor.swift`.

When adding a file to `Sources/Shared/`, both apps pick it up automatically. Since every `Sources/<Target>` folder is now a `buildableFolder`, no `Project.swift` edit or `tuist generate` is needed: Xcode resolves a synchronized folder's contents at build time. Only the `resources:` lists and `KernelAppTests`' two reach-up files still glob or list explicitly, because a synchronized `Resources/` folder would also bundle the xcconfigs and entitlements sitting beside the assets.

### Tests never touch `UserDefaults.standard`

A hosted test bundle shares the app's settings domain, so a test writing `.standard` mutates the person's real settings. The pre-004 `BuildArgumentsTests` deleted the person's configuration keys as its per-test "reset".

Production code that needs a store for tests takes it as a parameter defaulting to `.standard`; `DaemonConfig.Snapshot(reading:)` and `KernelAppSettings(defaults:)` already use this seam. The test side calls `makeVolatileDefaults()` from `Sources/SharedTests/VolatileDefaults.swift`. That helper creates a scratch suite named after the calling test's file and function, reused and cleared per run instead of piling `dev.21.tests.*` property lists into the app container.

Parameterized `@Test(arguments:)` cases must pass a `distinguisher`, and helpers wrapping the call must forward its `fileID`/`function`/`distinguisher` defaults. See the file's doc comment. That file is `Foundation`-only, so it takes no `NODEAPP_TESTS`/`KERNELAPP_TESTS` discriminator; the flag dance is only for files that `@testable import` the app module.

## `swift-tor` is workspace-only

`Project.swift` pins Tor as a remote dependency, exact-versioned:

```swift
packages: [
    .package(path: ".."),
    .remote(url: "https://github.com/21-DOT-DEV/swift-tor.git", requirement: .exact("0.1.1")),
]
```

It is deliberately not declared in the root `Package.swift`. Public SPM consumers of `Bitcoin` and `BitcoinKernel` should not pay the resolution cost, or accept the closure of transitive dependencies from `swift-tor`, for a package only the demo apps use.

Bumping the pin requires updating `Project.swift` and regenerating the workspace so the ignored resolution state at `Projects/Bitcoin.xcworkspace/xcshareddata/swiftpm/Package.resolved` records the new pin. The tracked `Projects/.package.resolved` is a stale legacy duplicate that `tuist generate` does not update or consume; do not use it as evidence of the resolved Tor version. Never relax `.exact(...)` to `.upToNextMajor(...)` or `.branch(...)` without an explicit ask; Tor's pre-1.0 API is not stable.

## Tor toggle and daemon coordination

The `NodeApp` Tor integration demonstrates how a real consumer wires Tor into Bitcoin Core's `-proxy=` argument:

| Action | Result |
|---|---|
| Tor toggle ON | `TorClient` starts via `TorViewModel.start()`; bootstrap progress shown via `TorStatusView` |
| Tor toggle OFF | `TorClient` stops via `TorViewModel.stop()`; also clears `private_broadcast_enabled` in `UserDefaults` to prevent a stale preference from later leaking `-privatebroadcast=1` |
| Start Node, Tor off | Allowed — `canStartNode = !torEnabled \|\| torViewModel.isReady` evaluates true; daemon launched without `-proxy=` |
| Start Node, Tor ready | Daemon launched with `-proxy=<host>:<port>` from the live SOCKS endpoint via `DaemonConfig.buildArguments(torProxy:)` |
| Start Node, Tor bootstrapping | Start button disabled; "Waiting for Tor to bootstrap" hint shown in `ContentView.swift` |
| Stop Node | `NodeViewModel.stop()` shuts down the daemon by sending the `stop` RPC and calling `Daemon.waitUntilStopped()`; Tor keeps running until the user toggles it off |
| Private Broadcast toggle | UI gated by `!torEnabled \|\| !torViewModel.isReady` in `ConfigurationView.swift`; even if the persisted preference is true, `DaemonConfig` requires both `torEnabled` and `torProxy != nil` before emitting `-privatebroadcast=1` |

Key files:

| File | Purpose |
|---|---|
| `Sources/Shared/TorViewModel.swift` | Tor lifecycle (`@Observable`, `@MainActor`); compiled into both `NodeApp` and `KernelApp` |
| `Sources/Shared/TorStatusView.swift` | SwiftUI status indicator shared across both apps |
| `Sources/Shared/URLSessionConfiguration+Tor.swift` | SOCKS5 helper for `URLSession` over Tor |
| `Sources/NodeApp/DaemonConfig.swift` | Type-safe `BitcoinConfig` argument builder |
| `Sources/NodeAppTests/TorViewModelTests.swift` | Unit tests for state-machine logic, with no network |
| `Sources/NodeAppTests/TorIntegrationTests.swift` | Live Tor lifecycle test, marked `.disabled("Requires network access — run manually")` |

## `DaemonConfig.buildArguments(torProxy:)` contract

Builds daemon command-line arguments using `BitcoinConfig` from the `Bitcoin` library. The type-safe entry point is `static func buildArguments(torProxy: String? = nil) -> [String]`:

```swift
// Without Tor
let args = DaemonConfig.buildArguments()

// With Tor, using the proxy address from TorViewModel
let args = DaemonConfig.buildArguments(torProxy: torViewModel.proxyAddress)
```

When `torProxy` is `nil` and `tor_enabled` is true, the builder omits `-proxy=`. That output is not safe for a caller that expects Tor: it would start the daemon on clearnet, and because `-proxy` is a startup argument the daemon cannot move onto Tor later without a restart. Waiting for a ready proxy or declining the launch is a caller-side precondition; the permissive builder does not enforce it. Unattended runs meet it through `NodeAutomation.startArguments`, which throws `.privateNetworkNotReady` instead of using the permissive builder output. When `tor_enabled` is false, the `torProxy` parameter is ignored.

## `Localizable.xcstrings` is Xcode-owned

`Resources/NodeApp/Localizable.xcstrings` is the string catalog through which `IntentDialog` text and every other `Localizable` literal resolve. Extraction is already on through `SWIFT_EMIT_LOC_STRINGS = YES` in `Shared.xcconfig`, so Xcode repopulates the catalog from compiled code on every build.

Commit the fully populated file rather than hand-trimming it, and never reformat it with a generic JSON formatter; Xcode owns even the whitespace style. Dialog text must arrive as a `LocalizedStringResource` template, never `IntentDialog(stringLiteral:)` on a rendered `String`, which turns the sentence into its own lookup key. `NodeRunReport.dialogTemplate` and `dialogText` are the pattern from feature 004, task T004.

## Manual Tor integration testing

`TorIntegrationTests` is unconditionally `.disabled` so CI never depends on the live Tor network. Selecting it with `-only-testing:` does not override that trait; the run would report the test as skipped and still exit successfully. To run it manually, temporarily comment out the `.disabled("Requires network access — run manually")` trait in `Sources/NodeAppTests/TorIntegrationTests.swift`, keep that edit uncommitted, generate the workspace with the pinned package-clone directory shown in “What CI runs”, and then run:

```bash
xcodebuild test \
    -skipMacroValidation -skipPackagePluginValidation \
    -workspace Projects/Bitcoin.xcworkspace \
    -scheme Bitcoin-Workspace \
    -destination 'platform=macOS' \
    -derivedDataPath .derivedData \
    -only-testing:NodeAppTests/TorIntegrationTests \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO
```

Restore the `.disabled` trait afterward. Tor bootstrap takes 30–60 seconds cold, or 5–10 seconds with a cached consensus. The test has a 3-minute timeout.

## Privacy manifests

Both apps ship `Resources/<App>/PrivacyInfo.xcprivacy`, bundled through `resources:` in `Project.swift`. Both declare the same four categories:

- `UserDefaults`/`CA92.1`
- `FileTimestamp`/`C617.1`
- `DiskSpace`/`E174.1`
- `SystemBootTime`/`35F9.1`

The identical set is deliberate. The vendored kernel and daemon C++ links statically into each app executable, so its `stat`, `statfs`, and `sysctl(KERN_BOOTTIME)` calls are the app's calls at upload validation. SDK resource-bundle manifests are not reliably consulted; see firebase-ios-sdk#12557.

The package's own product-target manifests, `Sources/Bitcoin/PrivacyInfo.xcprivacy` and `Sources/BitcoinKernel/PrivacyInfo.xcprivacy`, exist for consumers' privacy reports, not as a substitute. If a vendor sync adds or drops a required-reason call site, update all four manifests together. `35F9.1` is the closest approved fit for `randomenv.cpp`'s entropy mixing of `kern.boottime`; no reason literally says "entropy".

## Entitlements

Both `NodeApp.entitlements` and `KernelApp.entitlements` declare:

- `com.apple.security.network.client` — required for Tor SOCKS outbound connections and, in `NodeApp`, HTTP RPC traffic to the local daemon
- `com.apple.security.network.server` — `NodeApp` uses this for the local RPC listener bound by `bitcoind`; `KernelApp` ships with it for parity but does not currently bind a server port

Revisit `KernelApp`'s server entitlement on the next entitlements review and drop it if no inbound listener has shipped.

## Shared, Debug, and Release xcconfig pattern

Project-level and app targets use a three-file xcconfig layout under `Resources/<Target>/`:

- `Shared.xcconfig` — common settings such as versioning, module verifier, and security analyzers
- `Debug.xcconfig` — uses `#include "Shared.xcconfig"` plus debug overrides
- `Release.xcconfig` — uses `#include "Shared.xcconfig"` plus release overrides

The Project layer additionally has `Resources/Project/Local.xcconfig` for developer-machine overrides; it is gitignored. The test bundles, `NodeAppTests` and `KernelAppTests`, currently use only `Debug.xcconfig` and `Release.xcconfig`. If a test target grows enough common configuration to warrant it, lift that configuration to a `Shared.xcconfig` rather than duplicating it.

When adding a new target, follow this pattern rather than putting all settings in `Project.swift`. It keeps build configuration auditable in plain text.

## Platform details

- **Toolchain: Xcode 27+** — the demo apps require the iOS 27 SDK to build. The iOS-27-only `SyncNodeLongRunningIntent` has no compile fence, so an older Xcode fails loudly on its symbols rather than silently producing an app without the action. The runtime floor is unchanged: iOS 18+ devices run an Xcode-27 build with only the baseline action published. This floor is demo-app-only; the SPM package's own toolchain requirement is unchanged.
- **macOS 15+** — primary; every target builds and runs in CI.
- **iOS 18+** — both apps declare `destinations: [.iPhone, .iPad, .mac]` in `Project.swift` and have iOS-specific UI paths such as `#if !os(macOS)` blocks in `ConfigurationView.swift` and `CommandDetailView.swift`. Both apps build and run their test bundles on the iOS Simulator on every push and pull request through `tuist-apps.yml`. If iOS regressions surface from the next Bitcoin Core vendor sync touching `<sys/random.h>`, `<net/route.h>`, or `<sys/sysctl.h>`, check `Development/Patches/bitcoin/ios-netif-guard.md` for the existing carve-out pattern.
- **visionOS 2+ / tvOS 18+** — staged as commented matrix rows in `tuist-apps.yml`. tvOS carries `KernelApp` only because the `Bitcoin` product's `execvp()` is `__TVOS_PROHIBITED`, mirroring the per-scheme split in `apple-builds.yml`.
