# Bitcoin Tuist Workspace

A Tuist-managed Xcode workspace with two demo apps (`NodeApp`, `KernelApp`) and their UI/logic test bundles, layered on top of the SPM package. Use this directory when you want to **see swift-bitcoinkernel running** — the SPM package itself is the thing to depend on; this workspace exists for hands-on exploration.

## Quick Start

```bash
# Generate the Xcode workspace
swift package --disable-sandbox tuist generate -p Projects/ --no-open

# Open it
open Projects/Bitcoin.xcworkspace
```

Then pick a scheme (`NodeApp` or `KernelApp`) and ⌘R.

## What's in here

### Demo apps

| App | What it demonstrates | Run |
|---|---|---|
| **NodeApp** | Embedded `bitcoind` lifecycle, RPC client, optional Tor SOCKS proxy, `BitcoinConfig` builder | `tuist build NodeApp -p Projects/ --platform macos` |
| **KernelApp** | `BitcoinKernel` chain sync via `BlockchainSync` over `EsploraBlockSource`, with optional Tor-routed block downloads | `tuist build KernelApp -p Projects/ --platform macos` |

> [!NOTE]
> Tuist commands run via the SwiftPM plugin: prefix with `swift package --disable-sandbox`. CI ([`tuist-apps.yml`](../.github/workflows/tuist-apps.yml)) builds and tests both apps on macOS and the iOS Simulator with these commands, so a CI cell reproduces locally as `tuist test <App> -p Projects/ --platform <macos|ios>`.

### App test bundles (Tuist)

- **NodeAppTests** — UI/logic tests for `NodeApp`, including `TorViewModelTests` (state-machine, no network) and `TorIntegrationTests` (live Tor lifecycle, `.disabled` by default).
- **KernelAppTests** — UI/logic tests for `KernelApp`.

### SPM test targets (run alongside, not part of the Tuist workspace)

The package's own tests live under `Tests/` and are run with `swift test` from the repository root:

- **BitcoinTests** — Bitcoin library tests (`Bitcoin` target), including RPC model decode tests with fixture vectors under `Tests/BitcoinTests/Fixtures/`.
- **BitcoinKernelTests** — `BitcoinKernel` target tests.

### Run everything (apps + their bundles) via Tuist

```bash
swift package --disable-sandbox tuist test Bitcoin-Workspace -p Projects/ --platform macos
```

Or fall back to `xcodebuild` when you need finer-grained control:

```bash
xcodebuild test \
    -workspace Projects/Bitcoin.xcworkspace \
    -scheme NodeAppTests \
    -destination 'platform=macOS'
```

## Platforms

Requires **Xcode 27+** (iOS 27 SDK) to build — the iOS-27-only Shortcuts action has no compile fence, so an older Xcode fails loudly on its symbols rather than silently shipping an app without it. The SPM package itself has no such floor.

Both apps declare `destinations: [.iPhone, .iPad, .mac]` in `Project.swift` and have iOS-specific UI paths in their sources.

- **macOS 15+** — primary; everything builds and runs.
- **iOS 18+** — both apps build and run their test bundles on the iOS Simulator in CI ([`.github/workflows/tuist-apps.yml`](../.github/workflows/tuist-apps.yml)), alongside macOS.

visionOS (both apps) and tvOS (`KernelApp` only — the `Bitcoin` product's `execvp()` is `__TVOS_PROHIBITED`) are planned; `tuist-apps.yml` has commented matrix rows ready to enable.

## Going deeper

For always-on project rules, see [`Projects/AGENTS.md`](AGENTS.md). For Tor wiring, the `DaemonConfig` builder, integration-test recipes, entitlements, and the Shared/Debug/Release xcconfig pattern, see [`Development/Guides/demo-apps.md`](../Development/Guides/demo-apps.md). For project-wide architecture and the vendir vendoring flow, see the root [`AGENTS.md`](../AGENTS.md).
