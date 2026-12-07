# AGENTS.md (swift-bitcoinkernel)

A Swift 6.3 package wrapping Bitcoin Core: daemon lifecycle (`Bitcoin` target) and consensus validation (`BitcoinKernel` target). Supports macOS 15+, iOS 18+, visionOS 2+, and tvOS 18+ (BitcoinKernel only — `Bitcoin` depends on `execvp()`, marked `__TVOS_PROHIBITED`). Uses Swift C++ interoperability mode and C++20.

## Commands

- Quick build: `swift build`
- Test: see Validation below — the suite is intentionally split into two process-separated invocations, so plain `swift test` is not the authoritative form
- Build with wallet trait: `swift build --traits wallet`; test with wallet trait through the Validation commands below
- Vendor sync: `vendir sync && cat Development/Patches/bitcoin/*.patch | git apply -` (copies the pinned files into `Sources/` and `Tests/`, then applies the local patches; verify with the command in the `vendir.yml` header)
- Generate DocC: `swift package generate-documentation --target Bitcoin --analyze --warnings-as-errors` (repeat for `BitcoinKernel`)

Tuist workspace commands live in [`Projects/AGENTS.md`](Projects/AGENTS.md).

## Validation

Before finishing package changes on macOS, run the two process-separated test invocations:

- `swift test --skip 'BitcoinTests\.BitcoinTests/'` — package tests except the embedded-daemon suite
- `swift test --filter 'BitcoinTests\.BitcoinTests/'` — embedded-daemon suite isolated in its own process
- Repeat both with `--traits wallet`
- On-demand exit tests: `RUN_EXIT_TESTS=1 swift test --no-parallel`; the process-separation rationale and the `.kernelSerialized`/`.tags(.exitTest)` rules are in [`Development/Guides/ci.md`](Development/Guides/ci.md) § "Kernel and daemon test process rules"

Platform-specific validation:

- Linux: `docker build .`
- iOS cross-compile: `xcrun xcodebuild -skipMacroValidation -skipPackagePluginValidation build -scheme "BitcoinKernel-Package" -destination generic/platform=iOS`
- visionOS cross-compile: same as iOS, substituting `generic/platform=visionOS`
- tvOS cross-compile: same shape, but use `-scheme "BitcoinKernel"` and `generic/platform=tvOS`; the umbrella scheme fails on tvOS because `Bitcoin` uses `execvp()`
- DocC validation: `swift package generate-documentation --target Bitcoin --analyze --warnings-as-errors` (repeat for `BitcoinKernel`)

## Xcode sessions

When running inside Xcode's coding assistant, optimize for two separate outcomes: reviewable edits and correct validation.

- **Ordinary text edits**: use the agent file edit/write lane that Xcode renders as a reviewable artifact. In Agent Client Protocol sessions this is normally the absolute-path `edit`/`write` lane, not `XcodeWrite` or `XcodeUpdate`. Do not use shell redirection, Python file rewrites, or other ad-hoc byte manipulation for ordinary text edits.
- **Artifact caveats**: artifact rendering is controlled by the agent host and connection, not by the repository. If a new host does not show artifacts, verify once with a small edit and use the normal git diff as the review mechanism. Artifact tracking is review-only: it must not stage, unstage, commit, or otherwise mutate git state. Some agent hosts have had index-mutating artifact implementations, so report immediately if the artifact lane changes `git status`.
- **Reads and searches**: use the lane that preserves correct paths and bounded output. `XcodeRead`, `XcodeGrep`, and `XcodeGlob` are useful for workspace-relative project structure; ordinary read and search tools are appropriate for absolute filesystem paths. Neither lane creates review artifacts because reads and searches do not modify files.
- **Xcode-only capabilities**: use `xcode-tools` for capabilities plain text editing cannot represent: `BuildProject`, `RunAllTests`/`RunSomeTests`, schemes, destinations, target settings, compiler flags, previews, simulator/device actions, debugger actions, `DocumentationSearch`, and project-structure discovery.
- **Xcode-owned formats**: use `AddEntitlement`, `AddInfoPlist`, and `StringCatalogEdit` for entitlement files, Info.plist keys, and string catalogs instead of editing those formats as text.
- **Project membership**: use `XcodeWrite` when project-structure membership is the point of the operation, such as inserting a file into a non-synchronized Xcode group. Use `XcodeUpdate` only when a workspace-relative Xcode edit is specifically needed and the artifact-producing lane is unavailable or unsuitable. Swift Package Manager target discovery and Tuist `buildableFolders` already pick up ordinary source files from disk in this repository.
- **Builds and tests**: use `BuildProject`, `RunAllTests`, or `RunSomeTests` for quick interactive feedback only when the active scheme and test plan already match the task. The exact validation commands above remain authoritative; do not let Xcode's currently selected scheme redefine what counts as tested. Avoid switching the user's scheme, destination, or test plan unless the task requires it.
- **Terminal output**: keep long build output out of the conversation. If a shell build is necessary, redirect output to a file and inspect the tail or focused matches.
- **Availability and permissions**: Xcode tool availability and approval behavior vary by Xcode version, workspace state, agent host, and user settings. Do not assume a tool exists or is pre-approved; fall back to the file and shell lanes when appropriate.

## Non-obvious patterns

- **C++ interop**: The `Bitcoin` Swift target uses `.interoperabilityMode(.Cxx)` (see `SwiftSetting.bitcoinSettings` in `Package.swift`). C++ exceptions must be caught at the Swift boundary and converted to Swift errors — they must NOT propagate into Swift code. Unsafe code is isolated behind clearly named abstractions; public API callers never reason about C++ lifetimes.
- **Dual targets**: `Bitcoin` wraps `bitcoind` (embedded daemon + RPC client). `BitcoinKernel` wraps `libbitcoinkernel` (consensus validation only). `BitcoinKernel` is a node layer consumed by wallets/SDKs, not a wallet itself.
- **Wallet trait**: Wallet functionality is gated behind the `wallet` package trait. Xcode does not resolve `.when(traits:)` for Swift settings, so source files use `#if Xcode || ENABLE_WALLET` guards — preserve these when editing.
- **Vendir vendoring flow**: the sync commands in the header of `vendir.yml` first download the pinned Bitcoin Core tag into `.vendir-upstream/bitcoin/` (gitignored filtered upstream download, not a Git checkout) and copy from there into `Sources/{bitcoind,libbitcoinkernel,crc32c,leveldb,minisketch,secp256k1}/` and `Tests/BitcoinTests/Fixtures/`, then apply the local patches directly onto `Sources/`. Do NOT edit extracted files directly; changes are overwritten on next sync. Local modifications for SPM/embedded use are maintained as patches under `Development/Patches/bitcoin/`, whose paths are this repository's (`Sources/bitcoind/src/...`). Hand-written `module.modulemap` stubs, `bitcoin-build-config.h` replacements, forwarding headers, and bridge sources survive sync via vendir `ignorePaths` — see `Development/Patches/README.md` § "Custom build files". Bitcoin Core release bumps follow [`Development/Guides/bumping-bitcoin-core.md`](Development/Guides/bumping-bitcoin-core.md).
- **BlockchainSync**: Value-type configuration (`BlockchainSync`) exposing a typed `AsyncSequence` of `Update` snapshots. Follows Apple's `CLLocationUpdate.liveUpdates(_:)` pattern. Cancel by breaking the `for await` loop or cancelling the enclosing `Task`; cleanup calls `Context.interrupt()`. Errors arrive as `.failed(reason)` terminal states (non-throwing). `Foundation.Progress` is KVO-observable for SwiftUI and `BGContinuedProcessingTask` integration.
- **BlockSource protocol**: Hash-addressed block delivery. All `Data` hashes are in internal (kernel) byte order. Implementations speaking to external services that use display-order hex (Esplora) are responsible for reversing bytes at the boundary.
- **Privacy manifests**: `Sources/Bitcoin/PrivacyInfo.xcprivacy` and `Sources/BitcoinKernel/PrivacyInfo.xcprivacy` ship in each product's resource bundle (Darwin-gated `.copy` + `exclude`, the swift-crypto pattern) declaring the required-reason calls the vendored C++ makes: `FileTimestamp`/`C617.1` (`stat`/`fstat`/`fs::file_size`), `DiskSpace`/`E174.1` (`fs::space`, `statfs`), `SystemBootTime`/`35F9.1` (`sysctl(KERN_BOOTTIME)` in `randomenv.cpp`). Recheck against a grep after every vendor sync — the manifests describe upstream code, so upstream changes can invalidate them.
- **Tor integration**: SOCKS5 proxy via `URLSession` configuration. `EsploraBlockSource` accepts a proxied session for Tor-routed block downloads. `Daemon.start()` calls `bitcoin_socks_reset()` to clear the sticky `g_socks5_interrupt` flag between in-process restarts.
- **RPC transport**: `RPCTransport` protocol with 4 implementations: `DirectTransport` (in-process C bridge), `HTTPTransport` (Basic auth, conforms to `WalletCapableTransport`), `CookieTransport` (cookie file auth, conforms to `WalletCapableTransport`), `AutoTransport` (auto-detects best transport per call). `AutoTransport` routes non-wallet RPCs through `DirectTransport` and wallet RPCs through the configured HTTP transport.
- **Configuration builder**: `BitcoinConfig` uses phantom types for network scoping. Options are additive (each method returns `Self`). Use presets (`BitcoinConfig.regtest()`, `.signet()`, etc.) for common configurations.

## Boundaries

- **Never**: emit private keys or sensitive material; weaken constant-time code in vendored C sources; edit extracted `Sources/{bitcoind,libbitcoinkernel,secp256k1,...}/` files directly; add runtime dependencies outside the allowlist (`swift-boost`, `swift-event`, system `sqlite3`) without a constitutional amendment; reimplement Bitcoin consensus rules, validation logic, or P2P protocol behavior in Swift; expose raw C++ pointers or types through public Swift API.
- **Ask first**: add new third-party dependencies; broaden CI permissions; change the pinned Bitcoin Core version in `vendir.yml`.
- **At release (tag time)**: pin every dependency to `exact:` or `revision:`. Never ship a tagged release with a `branch:` requirement, which is non-reproducible.
- See the [21-DOT-DEV contributing guidelines](https://github.com/21-DOT-DEV/.github/blob/main/CONTRIBUTING.md) for branching and commit guidelines. See [SECURITY.md](SECURITY.md) for vulnerability reporting.

## Commit messages

Conventional-Commits subjects. Squash-merge makes the PR title the commit subject and the PR description the body — write both in this format.

- **Subject**: `type(scope): Summary` — imperative, capitalized, no trailing period, ~50 chars. Types: `feat`/`fix`/`refactor`/`docs`/`test`/`ci`/`chore`; the scope names the area (`feat(NodeApp):`, `fix(kernel):`).
- **Body**: the pull request description format in [`Development/Guides/pull-request-descriptions.md`](Development/Guides/pull-request-descriptions.md) — a concise headed minimum (`Problem`/`Change`/`Evidence`) that expands only for defined consequence triggers. Prose stays unwrapped, one paragraph per logical point; reasoning that outlives the feature graduates to an ADR instead (`Development/README.md`).

## Scoped guidance

Read the scoped instruction file before editing files in its directory:

- [`.github/AGENTS.md`](.github/AGENTS.md) — automated GitHub workflow and permission rules
- [`Projects/AGENTS.md`](Projects/AGENTS.md) — Tuist-managed demo apps and workspace generation

## Planning artifacts

Everything about how this project is developed lives under
[`Development/`](Development/README.md): the charter (`constitution.md`), the phase plan
(`Roadmap/`), one `plan.md` per feature (`Specs/`), decision records (`ADRs/`), and operational guides (`Guides/`).
That folder's README is authoritative for what goes where and this file does not repeat
it.

Two rules are worth knowing before writing anything there. A plan is **corrected in
place** when review changes its design, never appended to with a note saying an earlier
section is now wrong. A decision that outlives its feature becomes an ADR. Plans carry
no status log, review log, or round-by-round history.

## Maintenance

- Keep scoped `AGENTS.md` files limited to deltas; avoid duplicating root guidance.
- Keep always-on instructions short and critical; move situational detail into the operational guides linked from the scoped files.
- Update when build/test workflows, toolchain versions, platform requirements, or CI runners change.
- Update when new phases from [`Development/Roadmap/`](Development/Roadmap/README.md) are completed.
- Plan non-trivial features as `Development/Specs/NNN-slug/plan.md`, starting from
  `Development/Specs/_template/plan.md`. A feature's status lives in that plan's frontmatter
  and nowhere else; the index tables are generated by `Development/Tools`
  (`swift run --package-path Development/Tools plans`).
