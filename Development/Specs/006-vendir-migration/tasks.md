# Tasks — 006 · Migrate Bitcoin Core vendoring from subtree extraction to vendir

Ordered work for [the plan](./plan.md); rationale in
[research.md](./research.md). No `spec.md` — repository tooling with no
user-facing requirements; the parity check is the red→green seam (a wrong
pattern shows as a diff against the committed tree).

Format: `- [ ] TNNN [P?] what lands · files`. `[P]` marks a task with no
prerequisites. Phase headers close on a **checkpoint** stating what must be
true before the next phase starts. Tick the box in the same change that lands
the task; a checkpoint records measured results as they are verified.

## Phase 0 — Config and recipe (landed)

- [x] T001 `vendir.yml`: `git:` checkout entry + 6 source slices + 1
  fixture slice; `ignorePaths` preserve set; license `includePaths`;
  `minimumRequiredVersion: 0.47.0` · `vendir.yml`
- [x] T002 First sync command: `Scripts/vendor-sync.sh` (fetch → patch the
  checkout → copy → two fixups) · `Scripts/vendor-sync.sh`
- [x] T003 `.gitignore`: `.vendir-tmp*`, `.vendir-upstream/` · `.gitignore`

**Checkpoint:** one sync fetched the pinned tag once and filled every
destination; the config parsed under vendir 0.47.0.

## Phase 1 — Byte-parity proof (landed)

- [x] T004 Run the sync · `vendir.lock.yml` generated
- [x] T005 Diff-verify every destination against the committed tree ·
  `git status`, `git diff`, `diff -r`
- [x] T006 Iterate `includePaths`/`excludePaths`/`ignorePaths` until the
  post-sync tree is clean · `vendir.yml`

**Checkpoint:** the vendored destinations reproduced byte for byte, modulo
the declared license additions and upstream drift recorded in the phase's PR;
the lock's SHA equaled the peeled `v31.0` tag.

## Phase 2 — Teardown (landed)

- [x] T007 Remove the committed mirror · `Vendor/` (deleted)
- [x] T008 Remove the extraction manifest · `subtree.yaml` (deleted)
- [x] T009 Drop `swift-plugin-subtree` and exclude vendored license files ·
  `Package.swift`

**Checkpoint:** `swift package describe` resolves; the committed mirror,
manifest, and plugin are gone.

## Phase 3 — Design realignment (PR 1)

- [x] T010 Correct the plan, research, and task list in place for the
  two-command end state and the seven-PR delivery shape, and account for
  the reviewed agent-guidance restructuring carried in the same PR, including
  rewriting the two scoped agent-instruction files as concise deltas and
  moving their detailed operational guides into `Development/Guides/` ·
  `Development/Specs/006-vendir-migration/{plan,research,tasks}.md`,
  `AGENTS.md`, `.github/AGENTS.md`,
  `Projects/{AGENTS,README}.md`,
  `Development/README.md`,
  `Development/Guides/{ci,demo-apps,bumping-bitcoin-core}.md`,
  `Development/ADRs/0006-unattended-runs-never-bypass-tor.md`,
  `Development/Specs/005-reliable-clones/research.md`,
  plus comment-only corrections in
  `.github/workflows/{apple-builds,tuist-apps}.yml`, `Dockerfile`, `.gitignore`,
  `Projects/Project.swift`, and
  `Tests/BitcoinKernelTests/{BlockTipTests,LoggingTests}.swift` and
  `Tests/BitcoinKernelTests/Support/{KernelSerialization,TestTags}.swift`
- [x] T011 Record the durable decisions: ADR 0012 written, ADR 0010 marked
  superseded, and ADR 0011 given a dated correction; regenerate the indexes ·
  `Development/ADRs/0012-vendor-sync-is-two-plain-commands.md`,
  `Development/ADRs/0010-vendir-replaces-subtree-mirror.md`,
  `Development/ADRs/0011-single-fetch-upstream-checkout.md`,
  `Development/{Specs,ADRs}/README.md`

**Checkpoint:** `swift run --package-path Development/Tools plans --check`,
the Development tools tests, and Vale are green; no executable behavior, build
setting, workflow behavior, or test behavior changes.

## Phase 4 — Header-copy cleanup (PR 2)

- [x] T012 Replace the two hand-copied upstream headers with forwarding
  headers, delete the three unused duplicated build-setting headers, remove
  the transitional script's unconditional `memenv.h` copy, and make the
  transitional `vendir.yml`/`Scripts/vendor-sync.sh` preservation rules
  match that layout ·
  `Sources/libbitcoinkernel/include/bitcoinkernel.h`,
  `Sources/leveldb/include/leveldb/helpers/memenv/memenv.h`,
  `Sources/bitcoind/include/`, `vendir.yml`, `Scripts/vendor-sync.sh`,
  `.gitattributes`, `Development/Guides/bumping-bitcoin-core.md`
- [x] T013 Validate the slice with `swift build --build-tests` and the
  non-embedded package tests in default and `wallet` configurations · build

**Checkpoint:** the old pre-copy-patch sync still works without overwriting
either forwarding header, the forwarding headers compile, and no deleted
header is read by the build.

## Phase 5 — Fixture layout cleanup (PR 3)

- [x] T014 Sync the three used JSON fixtures into `Fixtures/rpc/` and
  `Fixtures/blockfilters/`, update the three test lookups, delete unused
  `rpc_psbt.json`, and remove the flattening fixup from the transitional
  script · `vendir.yml`, `vendir.lock.yml`, `Scripts/vendor-sync.sh`,
  `Tests/BitcoinTests/Fixtures/`,
  `Tests/BitcoinTests/Models/{BlockchainModelTests,RawTxPSBTUtilModelTests}.swift`
- [x] T015 Validate the affected fixture tests plus the non-embedded package
  suite · tests

**Checkpoint:** the old pre-copy-patch sync still works and the test bundle
finds every synced fixture in its new location.

## Phase 6 — Byte-preserving `vendir.yml` rewrite (PR 4)

- [x] T016 Rewrite the recipe so the download is filtered at fetch time,
  library entries copy from their own upstream subfolders, brace patterns
  replace expanded source-selection globs, `ignorePaths` remains a literal
  file list, the lock is regenerated, and the stale `crc32c_config`
  template comment is corrected · `vendir.yml`,
  `vendir.lock.yml`, `.gitignore`; update the instruction documents that
  treat the download as a Git checkout: `Development/Patches/README.md`,
  `Development/Patches/UPSTREAMING.md`, `Development/Patches/bitcoin/cmake-ios-library-build.md`, and
  `Development/Patches/bitcoin/tvos-execvp-feasibility.md`; update
  `Development/Guides/bumping-bitcoin-core.md`, which carries the executable
  bump-review probe, so that probe matches the rewritten `ignorePaths` set
- [x] T017 Prove the rewrite is byte-preserving by replaying the transitional
  sync, requiring no difference in the committed vendored tree, and running
  the `ignorePaths` shadow probe against the pinned release · scoped
  `git status --porcelain --ignored=matching`

**Checkpoint:** the copied tree is unchanged; only the recipe becomes simpler
and nearer its final shape, and no committed instruction document still
requires the download folder to be a Git checkout.

## Phase 7 — Patch relocation and script retirement (PR 5)

- [x] T018 Rewrite the five patches to this repository's `Sources/...` paths,
  move the maintained patch artifacts from `patches/` to
  `Development/Patches/`, and delete `Scripts/vendor-sync.sh` ·
  `Development/Patches/bitcoin/*.patch`, `Scripts/vendor-sync.sh` (deleted)
- [x] T019 Update every operational document that would otherwise still name
  the script or its ordering: the `vendir.yml` header, carrying the exact
  scoped status command beside the sync commands, root `AGENTS.md`,
  `SECURITY.md`, `Development/README.md`, `Development/Patches/README.md`,
  `Development/Patches/UPSTREAMING.md`, and `Development/constitution.md`;
  update `Development/Guides/bumping-bitcoin-core.md` if any of its steps
  change · those files
- [x] T020 Validate `vendir sync --locked`, then validate the ordered patch
  series `cat Development/Patches/bitcoin/*.patch | git apply -` followed by
  the exact scoped status comparison written in the plan, then run the
  non-embedded package suite in default and `wallet` configurations · sync,
  build

**Checkpoint:** the two plain commands reproduce the committed tree, no
documented sync command names the deleted script, and the package still
builds and tests.

## Phase 8 — CI freshness check (PR 6)

- [x] T021 Add `.github/workflows/vendir-check.yml`: path filters covering
  `.gitignore`, `.gitattributes`, and the two local composite actions as
  well as the recipe, patches, vendored outputs, and workflow;
  least-privilege permissions, checkout without persisted credentials,
  `github-git-auth`, vendir 0.47.0 pinned by SHA-256 and
  installed with `curl --retry`, `timeout-minutes: 15`, exact ordered
  destination-set validation plus upstream URL/ref/lock validation using
  the peeled release tag, locked sync through
  `retry-on-fetch-flake` with
  `cleanup-dirs: .vendir-upstream`, patch application, and an empty filtered
  scoped-status requirement. Add the vendir and
  upstream-probe failure signatures, plus matching self-test rows, to
  `signatures.tsv` in the same task so both retried commands can actually
  retry. Use the same scoped status paths as the recipe header, capturing
  and filtering output before testing emptiness rather than gating on the
  pipeline's exit code · `.github/workflows/vendir-check.yml`,
  `.github/actions/retry-on-fetch-flake/signatures.tsv`
- [x] T022 Document the workflow in both workflow inventories and the
  validation command list, and validate the workflow locally with
  actionlint · `.github/AGENTS.md`, `Development/Guides/ci.md`
- [x] T023 Confirm the workflow passes on a real GitHub runner · CI

**Checkpoint:** the CI job verifies upstream identity and reproduces the
committed tree with no tracked, untracked, or relevant ignored difference;
no branch-protection or required-check change is made.

## Phase 9 — Closeout (PR 7)

- [x] T024 Finish the explanatory documentation sweep: remaining patch
  memos, project documentation, and any stale sync references not required
  in PR 5 · documentation
- [x] T025 Update the roadmap and Spec 006 status when implementation is
  merged, regenerate the index tables, and keep the Development tools tests
  and Vale green · `Development/Roadmap/phase-10-vendir-migration.md`,
  `Development/Specs/README.md`, `Development/ADRs/README.md`
- [ ] T026 Final maintainer review of the landed series and its CI evidence ·
  `git status`, CI

**Checkpoint:** Spec 006 can move to `Implemented`; no migration validation
box remains unchecked except work explicitly deferred. `T026` is maintainer
acceptance rather than agent-validatable migration evidence. When the
maintainer records that judgment, tick `T026` and remove the outstanding-review
note near the top of `plan.md`.

## Pull-request slicing

| # | Landed | Pull request | Tasks | Changed lines | Depends on |
|---|---|---|---|---|---|
| 1 | [x] | Design realignment, decision records, and reviewed agent-guidance restructuring | T010, T011 | ~2,400 prose | — |
| 2 | [x] | Header-copy cleanup | T012, T013 | ~1,850, deletion-dominated | PR 1 |
| 3 | [x] | Fixture layout cleanup | T014, T015 | ~300, deletion-dominated | PR 2 |
| 4 | [x] | Byte-preserving `vendir.yml` rewrite | T016, T017 | ~330 | PR 3 |
| 5 | [x] | Patch relocation and script retirement | T018–T020 | ~250 | PR 4 |
| 6 | [x] | CI freshness check | T021–T023 | ~240 | PR 5 |
| 7 | [ ] | Closeout | T024–T026 | ~100 | PR 6 |

Row 7 is the closeout's own landing record, and `T026` is the maintainer's
acceptance gate. When the closeout merges and the maintainer records `T026`,
tick row 7 and remove this note.

Numbered order is the landing sequence. The PRs are strictly sequential and
all target `main`: existing workflows do not test pull requests targeted at
intermediate stack branches. Phases 0–2 already landed through the first two
migration PRs and are outside this table.

## Deferred

- GPG verification of the signed tag — vendir's verifier is the frozen
  `x/crypto/openpgp` (carvel-dev/vendir#456 unshipped).
- Updater automation — a bump stays a manual `ref:` edit, upstream review,
  sync, and PR.
