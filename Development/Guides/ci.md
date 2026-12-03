# CI guide

Detailed operational notes for GitHub configuration and CI workflows. Read the concise rules in [`.github/AGENTS.md`](../../.github/AGENTS.md) first; use this guide when changing workflows, composite actions, authentication, retry behavior, platform coverage, or validation commands.

## Workflow inventory

| Workflow | Trigger | Purpose |
|----------|---------|---------|
| `apple-builds.yml` | push/PR to `main` | macOS build and test, including the wallet trait; iOS and visionOS cross-compile of the umbrella scheme; tvOS cross-compile of the BitcoinKernel scheme only; DocC validation for Bitcoin and BitcoinKernel |
| `tuist-apps.yml` | push/PR to `main` | Build and test the Tuist demo apps (`NodeApp`, `KernelApp`) on macOS and the iOS Simulator through `xcodebuild build-for-testing` and `test-without-building` on the Tuist-generated workspace. Matrix: app × platform; `xcode-27` image only because Xcode 27 is the demo apps' minimum toolchain |
| `docker-builds.yml` | push/PR to `main` | Linux build and test through `docker build .` |
| `docc-release.yml` | release published or manual | Matrix build of DocC archives for Bitcoin and BitcoinKernel, then upload to release assets |
| `flake-hunt.yml` | manual only | Repeat one demo app's test bundle N times on CI hardware to hunt or disprove an intermittent failure. Never runs on push or PR |
| `development-docs.yml` | push/PR to `main` when `Development/**`, `.vale.ini`, `.vale/**`, or the workflow changes | Unit-test the checker in `Development/Tools`, verify frontmatter and generated index tables with `plans --check`, lint plan structure with Vale, and print document lengths as advisory output. Runs on `macos-26` because Swift ships preinstalled; never builds the package itself |
| `actions-selftest.yml` | push/PR to `main` touching `.github/actions/**` or itself; manual; weekly | Self-tests local composite actions. Healthy-path jobs on `macos-26` and `xcode-27` assert `github-git-auth`'s verdict outputs and independently re-derive the same facts; a same-repo-only `contents: write` canary keeps the scope probe's can-push arm exercised; an adversarial job injects a duplicate authorization header. The retry gate drives every `signatures.tsv` row through `retry.sh`, including negative rows, cleanup-directory guards, and wrapped-step output assertions. The weekly run is a runner-image drift canary |
| `vendir-check.yml` | push/PR to `main` touching the vendir recipe or lock, vendored patches, vendored output trees, `.gitignore`, `.gitattributes`, either local action it uses, or itself; manual | Reproduces the vendored Bitcoin Core files on `ubuntu-latest` and requires no difference. The job verifies the recipe's exact ordered destination set, verifies that its upstream tag still peels to the locked commit, installs vendir 0.47.0 by pinned SHA-256, retries only the upstream probe and locked sync through `retry-on-fetch-flake`, applies the concatenated patch series, and requires the scoped ignored-file-aware `git status` comparison to be empty. Advisory by design: no schedule and no required-check wiring |
| `workflow-lint.yml` | push/PR to `main` touching `.github/workflows/**`, `.github/actions/**`, or `.github/actionlint.yaml`; manual; weekly | Lints CI configuration on `ubuntu-latest`. The `lint` job runs pinned-checksum `actionlint`, which also shellchecks every `run:` block, plus shellcheck over the actions' `.sh` files; `auth-lint` mechanically checks the authorization rules with `yq`. The weekly run is a runner-image drift canary because `yq` and apt's shellcheck float with the image |

## Composite-action self-test contract

`actions-selftest.yml` is the executable specification for the local composite actions. Preserve these relationships when changing either action:

- Healthy-path jobs on `macos-26` and `xcode-27` assert `github-git-auth`'s verdict outputs — `header_count`, `probe_status`, and `scope` — and independently re-derive the same facts.
- A same-repo-only `contents: write` canary keeps the scope probe's can-push arm exercised.
- An adversarial job injects a repo-local duplicate `extraheader` and asserts `header_count=2` plus a non-ok probe.
- The `retry-gate` job drives every row in `.github/actions/retry-on-fetch-flake/signatures.tsv` through `retry.sh`. The table is the case list: adding a signature adds its test automatically, and each positive row must match its own sample and end with its kind's verdict word.
- `nomatch` rows invert that contract: they pin a shape that must not match and must classify as `unclassified` after one attempt, so a dead pattern cannot pass on an unrelated outcome.
- The cleanup-directory escape guard and the off-runner workspace fallback run against sentinel fixtures.
- `uses:`-wrapped cases assert the step outcome plus the `attempts`, `exit_code`, and `verdict` outputs under `continue-on-error`.
- One wrapped case passes `cleanup-dirs: ""` against a `.build` sentinel to prove the runner forwards the explicit empty value rather than substituting the input default.
- The weekly run is a runner-image drift canary because the wire assertions parse git's trace format, which only changes when an image does.

## Platform coverage

**Package**: macOS build and test; iOS and visionOS build-only cross-compiles; tvOS build-only cross-compile of BitcoinKernel only; Linux through Docker. watchOS is blocked by additional POSIX prohibitions (`fork`, `execvp`, and related calls) and is not in the matrix.

**Demo apps**: `tuist-apps.yml` builds and tests `NodeApp` and `KernelApp` on macOS and the iOS Simulator. visionOS for both apps and tvOS for `KernelApp` only are staged as commented matrix rows. The demo apps require Xcode 27 to build because of the iOS-27-only Shortcuts action with no compile fence; package workflows' `macos-26` usage is unaffected because SPM consumers never see `Projects/` sources.

## Workflow conventions

### Least-privilege `GITHUB_TOKEN` pattern

Set `permissions: {}` at the workflow level as a deny-by-default baseline for any job that omits its own block. Grant the minimum each job needs at the job level. For `actions/checkout`, that minimum is `contents: read`.

A bare `permissions: {}` at the job level strips `contents: read` and causes `actions/checkout` to fail with a 404 "repository not found" error on private repositories. This repository is public, but the grant stays: least privilege costs nothing and survives a visibility flip.

### Xcode result uploads

A failing or cancelled `tuist-apps.yml` job uploads Xcode's test record, the `.xcresult` bundle, as a downloadable artifact. The step must carry:

```yaml
if: (failure() || cancelled())
```

A step with no condition is skipped once an earlier step failed, and `failure()` alone still skips a cancelled run, exactly when the record matters. Use one record per retry attempt because xcodebuild refuses an existing bundle path, and one artifact name per matrix row because concurrent rows otherwise collide.

The `failure()` arm was verified end-to-end on a throwaway branch. The `cancelled()` arm follows GitHub's documented semantics — a cancelled job re-evaluates remaining steps' `if:` conditions, and `timeout-minutes` cancels rather than fails — but remains unverified until a cancelled or timed-out run is seen uploading.

### Intermittent failures

Reach for `flake-hunt.yml` before theorizing. One clean run proves little: at the roughly 1-in-30 rate seen in run 32344108476, 50 clean iterations give 82% confidence and 100 give 97%. The iteration-count arithmetic is in the workflow file; do not lower the default without redoing it.

`-retry-tests-on-failure` is deliberately never used because it re-runs failures and hides what the hunt is measuring.

### Workflow scripting style

- Use `env:` blocks for context values; do not inline `${{ }}` interpolation in `run:` scripts.
- Avoid fragile shell output capture for UTF-8 or multiline content. Prefer temporary files and tools such as `jq` reading from files.
- Every job declares a `timeout-minutes` bound. GitHub's 360-minute default is never the operating limit.
- Size timeouts from observed duration plus headroom for variance legs, usually about 3–4× steady state and larger where a named leg dominates, such as `brew install vale`, Docker base-image pulls, or release-artifact uploads.
- The comment at each `timeout-minutes:` key names its dominant leg. A cap tight enough to false-kill a slow but legitimate run is a cap that gets deleted.
- Steps whose purpose includes resolving packages carry their own bound: `timeout-minutes: 30` on the `tuist generate` steps, covering the whole retry loop.

## `github-git-auth` pairing rules

Any job that resolves Swift packages **on the runner** runs `./.github/actions/github-git-auth` immediately after `actions/checkout`, with `persist-credentials: false` on every checkout in the job. New jobs must carry both, in that order.

The action writes a global github.com `extraheader`. A checkout's own persisted credential is a second `Authorization` header, and github.com answers two headers with a bare `400`. This includes a checkout placed after the auth step, whose own fetch fails outright.

Documented exceptions:

- `docker-builds.yml` — package resolution happens inside the container, where runner-level git configuration cannot reach
- `docc-release.yml`'s `release` job — it fetches nothing and holds `contents: write`; its unused checkout is deleted rather than paired

### Self-repository variant

`docc-release.yml`'s `build` and `docc` jobs check out an explicit `ref:` — `release_tag` on manual re-runs — that can differ from the commit the workflow file came from. A `./` local-action path resolves from the checked-out tree and dies with `Can't find action.yml` on tags that predate the action.

Those jobs use:

```yaml
uses: $/.github/actions/github-git-auth
```

This self-repository reference resolves at the workflow's running commit and needs no checkout. It requires runner 2.336.0 or newer, which every GitHub-hosted image used by this repository meets, including `xcode-27`; hosted runners auto-update.

Every other job keeps `./` because it checks out the running commit. That form resolves correctly there and stays lint-clean: actionlint through 1.7.12 cannot parse `$/` until a release ships rhysd/actionlint#732, so `.github/actionlint.yaml` suppresses just that message in that one file. Ordering is unchanged either way: `$/` frees the action from needing the checkout to exist, but every checkout still runs before auth or its own fetch double-headers.

### Write-scope canary

The action is meant for `contents: read` jobs; its scope probe warns when a job token can push. A deliberate write-scope grant, currently only `actions-selftest.yml`'s canary, must carry a job-level `AUTH_LINT_EXEMPT` environment variable naming the reason.

`workflow-lint.yml`'s `auth-lint` job is the mechanical FR-009 gate. It parses every workflow with `yq` and fails the PR on:

- a write-capable job running the action without that marker
- the marker appearing in any other workflow file
- a checkout missing `persist-credentials: false`
- a checkout ordered after the auth step

## Package-resolution flags

Every `xcodebuild` invocation in a `github-git-auth`-using job carries:

```text
-scmProvider system -disablePackageRepositoryCache
```

This includes `xcodebuild -version`; a uniform rule is auditable and a per-invocation judgment call is not.

Every `swift`-family step that resolves packages carries:

```text
--disable-dependency-cache
```

The provider flag puts xcodebuild's clones on the system git that reads the authorization `~/.gitconfig`; the built-in provider's configuration handling is never relied on. The cache flags keep clones out of the shared repository cache whose mid-fetch death is fatal (swiftlang/swift-package-manager#9037), and the cache buys nothing on a fresh runner anyway.

The Dockerfile carries the same `--disable-dependency-cache` plus `GIT_HTTP_LOW_SPEED_LIMIT` and `GIT_HTTP_LOW_SPEED_TIME` environment bounds, the pieces that reach in-container where runner git configuration cannot.

## Fetch retry policy

Fetch-performing steps, such as `tuist generate` and dedicated resolve steps, retry through `./.github/actions/retry-on-fetch-flake`; never write an ad-hoc loop.

The retry gate is the signature table in `.github/actions/retry-on-fetch-flake/signatures.tsv`. A new signature lands there with a self-test case. The `actions-selftest` retry gate iterates the table itself, so a signature added without a row is the untested-logic gap the harness exists to close.

Callers pass `label` and `command` through `env:`, never interpolated into `run:`, plus a `cleanup-dirs` list naming every resolution-state directory the wrapped command writes. `tuist generate` lists root `.build` for the plugin resolve — remembering that `-p` is Tuist's argument, not SwiftPM's `--package-path` — and `$DERIVED_DATA/SourcePackages` for the repository-root `Tuist.swift` pin. See `Development/Guides/demo-apps.md` for the `TUIST_CLONED_SOURCE_PACKAGES_DIR` gate and the every-run `Verify pinned clones` invariant.

Wrap only fetch-only work. A retried test or build could mask a real regression. The iOS launch-crash `test-without-building` loop in `tuist-apps.yml` is the one deliberate exception: it re-runs test work, gated on a crash signature rather than a fetch signature.

## Development-plugin tag gate

swift-bitcoinkernel gates development plugins (`swift-plugin-tuist`, `swift-docc-plugin`) behind `Context.gitInformation?.currentTag`; see `Package.Dependency.developmentDependencies` in `Package.swift`. It returns an empty array when the package is resolved at a tagged ref, so consumers of tagged releases do not download development tooling.

Workflows that need those plugins, such as `docc-release.yml` invoking `swift package generate-documentation`, currently check out at the release tag, which excludes the plugin. If DocC generation regresses at tag time, this is the likely cause. The workaround is to delete the local tag before running the plugin, or to pin the plugin outside `developmentDependencies`.

`tuist-apps.yml` also needs `swift-plugin-tuist`, but it runs only on push and pull request to `main`, which is untagged, so the gate never strips it there.

## Gotchas

- The `permissions: {}` 404-on-checkout failure mode only surfaces on GitHub runners, not locally, and needs a private repository to appear at all. Always push a test branch to verify permission changes.
- `docc-release.yml` uses a matrix strategy of `[Bitcoin, BitcoinKernel]`, with a separate `release` job for artifact collection. Adding a new DocC target requires updating both the matrix list and the release job's download and upload steps.
- The umbrella scheme `BitcoinKernel-Package` builds both products. On tvOS it fails because the `Bitcoin` product transitively uses `execvp()`, which is marked `__TVOS_PROHIBITED`; the tvOS job uses the per-product `BitcoinKernel` scheme to skip `Bitcoin`. Do not switch the tvOS job back to the umbrella scheme without first guarding the `execvp()` call, or removing the dependency on it, in `Sources/bitcoind/src/util/exec.cpp`. watchOS is similarly blocked and would also need `fork`/`exec` guards in vendored C++ sources.
- `tuist-apps.yml` builds the demo apps, whose dependency graph combines the root package with `Projects/Project.swift`'s `swift-tor` pin. Shared transitive dependencies, notably `swift-event`, must resolve to one version or `tuist generate` fails before any build. This happened when root moved to `swift-event` 0.2.1 in PR #17 while `swift-tor` 0.1.0 still pinned 0.1.4; the fix was bumping the Tor pin to 0.1.1. When bumping `swift-event` in root, confirm the pinned `swift-tor` release agrees.
- `tuist-apps.yml` drives builds and tests with `xcodebuild` directly on the Tuist-generated workspace, not `tuist xcodebuild`. The `swift package tuist …` plugin forwards arguments verbatim to the Tuist binary, but SwiftPM's own command-line parser first reads xcodebuild's single-dash long flags as short-flag clusters: `-workspace` and `-scheme` contain `-c`, which swallows the next token as a `--configuration` value, and `--` leaks straight through to xcodebuild, producing `Unknown build action`. Use Tuist only for `generate`, then `xcodebuild build-for-testing` and `test-without-building` directly. The `swift-plugin-tuist` 4.195.11 pin in `Package.swift` is kept for the newer toolchain; this workflow does not depend on it.

## Kernel and daemon test process rules

libbitcoinkernel has process-global state: the `BCLog` logger singleton, `cs_main`, and the global chainstate. It is not safe under swift-testing's in-process parallelism. This is handled in test code, not with `--no-parallel`:

1. Any test that creates a `Context` or `ChainstateManager`, or mutates the global logger, carries the `.kernelSerialized` trait from `Tests/BitcoinKernelTests/Support/KernelSerialization.swift`. This `TestScoping` trait uses a shared `AsyncSemaphore` to serialize those tests against each other across all files and suites while everything else stays parallel. `.serialized` cannot do this because it only orders tests within one suite.
2. The Esplora `BlockSource` tests inject an in-memory `MockHTTPClient` through `HTTPDataFetching` instead of stubbing `URLProtocol`, so they hold no global state and touch no network. A prior path where `URLProtocol` interception failed, real DNS ran, and retries followed made them hang.

CI therefore runs the package as one parallel `swift test`, plus a second invocation that isolates the `Bitcoin Integration` daemon suite (`BitcoinTests.BitcoinTests/`) in its own process. The embedded `bitcoind`'s `StartLogging` and a kernel `LoggingConnection`'s `StartLogging` both `assert(m_buffering)` on the one global `LogInstance` and cannot share a process; this was the original `--traits wallet` SIGABRT.

The one exit test, `#expect(processExitsWith:)` in `bestEntryTrapsWhenRecoverySkipped`, guards the #35293 null dereference by verifying that the wrapper traps cleanly instead of SIGSEGV-ing in C. It carries `.tags(.exitTest)` and `.enabled(if: ProcessInfo…environment["RUN_EXIT_TESTS"] != nil)`, so it auto-skips in CI and runs on demand through:

```bash
RUN_EXIT_TESTS=1 swift test --no-parallel
```

Exit tests cannot run under the parallel runner because the spawn hangs amid the pool. They also cannot be `--filter`-isolated because the child re-enters the filtered run and recurses, which SE-0008 forbids. A full unfiltered serial pass is the only way.

The Tuist demo-app test bundles need the same protection and get it by referencing `Tests/BitcoinKernelTests/Support/KernelSerialization.swift` and `AsyncSemaphore.swift` through relative paths in `Projects/Project.swift` rather than duplicating them, so a fix lands once. With the reindex race fixed, 100 iterations found zero failures from suite overlap alone, so the trait is defense-in-depth there, not the thing that fixed run 32344108476.

New kernel-touching tests must carry `.kernelSerialized`. New exit tests must carry `.tags(.exitTest)` plus the `.enabled(if:)` gate; do not add them to a `--skip` list because the gate handles it. Reserve exit tests for guards whose failure mode is memory unsafety, not every `precondition`.

## iOS Simulator launch-crash retry

`tuist-apps.yml`'s iOS rows retry `xcodebuild test-without-building` up to five times, gated on a crash signature. The iOS-simulator test host intermittently segfaults at launch inside Apple's `UIApplicationMain` preparation, with `EXC_BAD_ACCESS` in `CFBundleGetIdentifier` or `_UIKitUserDefaults` leading to `NSUserDefaults` initialization. This happens before our code or the test runner attaches and surfaces as `Early unexpected exit … test runner crashed before establishing connection`, not as a test failure.

The crash report has zero frames from our targets. It is an Apple/CoreSimulator launch race, roughly 5–10% per launch locally and higher under CI load, reproduced with a clean cache. `--retry-count` cannot help because it retries tests that ran; here the host died before connecting. The loop re-invokes `test-without-building` to relaunch without rebuilding.

The retry fires only on that signature. Any other non-zero exit fails fast, and macOS rows are single-attempt, so a genuine regression is never masked.

Two further failure modes have been observed that share the `TEST EXECUTE FAILED` exit but mean different things — a launch-phase Mach IPC death that is equally safe to retry, and a mid-suite host `SIGTERM` that is not. See [`ios-simulator-test-failures.md`](ios-simulator-test-failures.md) for the taxonomy, verification recipes, and the sequenced fix plan.

## Validation commands

- **macOS package tests**: `swift test --skip 'BitcoinTests\.BitcoinTests/'` followed by `swift test --filter 'BitcoinTests\.BitcoinTests/'`; repeat both with `--traits wallet`
- **Exit test on demand**: `RUN_EXIT_TESTS=1 swift test --no-parallel`
- **Linux**: `docker build .`
- **iOS cross-compile**: `xcrun xcodebuild -skipMacroValidation -skipPackagePluginValidation build -scheme "BitcoinKernel-Package" -destination generic/platform=iOS`
- **visionOS cross-compile**: same as iOS, substituting `generic/platform=visionOS`
- **tvOS cross-compile**: same shape, but use `-scheme "BitcoinKernel"` and `generic/platform=tvOS`
- **DocC validation**: `swift package generate-documentation --target Bitcoin --analyze --warnings-as-errors` and repeat for `BitcoinKernel`
- **Tuist demo apps**: `swift package --disable-sandbox tuist generate -p Projects/ --no-open`, then `swift package --disable-sandbox tuist test <NodeApp|KernelApp> -p Projects/ --platform <macos|ios>`
- **Vendored-source reproduction**: `vendir sync --locked && cat Development/Patches/bitcoin/*.patch | git apply -`, then the scoped status pipeline written in the `vendir.yml` header. The pipeline prints nothing when the committed files match; the sync downloads about 250 MB
- **Workflow lint**: `actionlint -color` (uses shellcheck for `run:` blocks when shellcheck is installed)
- **Planning documents**: `swift test --package-path Development/Tools`; `swift run --package-path Development/Tools plans --check`; `vale Development/`
