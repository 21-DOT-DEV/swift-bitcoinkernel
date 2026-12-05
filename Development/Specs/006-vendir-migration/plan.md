---
feature: 006
title: Migrate Bitcoin Core vendoring from subtree extraction to vendir
phase: 10 · Vendir Migration
status: Implemented
updated: 2026-12-04
adrs: [0010, 0011, 0012]
---

# Migrate Bitcoin Core vendoring from subtree extraction to vendir

A tooling migration, not a library change. `vendir.yml` pins
`bitcoin/bitcoin` at a release tag. One `git:` entry downloads that tag
into a gitignored `.vendir-upstream/bitcoin` folder, filtered to source
files, and `directory:` entries copy subsets of it into the same
`Sources/` and `Tests/` destinations the subtree rules populated. This
replaces `subtree.yaml`, the `swift-plugin-subtree` dev dependency, and
the committed ~53 MB `Vendor/bitcoin` mirror (2,920 tracked files, 363
of them Python scripts nothing extracts).

The whole sync is two commands with no wrapper script:

```sh
vendir sync &&
  cat Development/Patches/bitcoin/*.patch | git apply -
```

`vendir sync --locked`, followed by the same ordered patch step and a scoped
status check that also reports ignored files, verifies that the committed files
reproduce from the pin. A `vendir-check` workflow runs that reproduction in
CI and first checks that the recipe's release tag still resolves upstream to
the commit recorded in the lock.

Decisions:
[ADR 0010](../../ADRs/0010-vendir-replaces-subtree-mirror.md) (vendir
replaces subtree and the mirror; superseded by 0012 on how the sync is
driven),
[ADR 0011](../../ADRs/0011-single-fetch-upstream-checkout.md) (one fetch
feeds every copy), and
[ADR 0012](../../ADRs/0012-vendor-sync-is-two-plain-commands.md) (two
plain commands, patches applied to the copied sources). Ordered work:
[tasks.md](./tasks.md). Evidence: [research.md](./research.md). No
spec.md: this is repository tooling with no user-facing requirements,
and acceptance is byte parity (§1).

> Outstanding verification: `T026` in [tasks.md](./tasks.md) is the
> maintainer's final review of the landed series and its continuous-integration
> evidence. Only the maintainer may record that judgment; this plan's
> `Implemented` status means the migration implementation has merged, not that
> maintainer acceptance has already occurred. When the maintainer records
> `T026`, remove this note.

## 1. Goal & success criteria

- `vendir sync`, followed by the ordered patch step, reproduces the six
  extracted trees (`Sources/{bitcoind,libbitcoinkernel,crc32c,leveldb,
  minisketch,secp256k1}/`) and `Tests/BitcoinTests/Fixtures/` byte for
  byte against the committed files.
- Nothing but vendir and git is needed to sync or verify. No script
  encodes ordering. A bare `vendir sync` is safe but incomplete: it leaves
  the copied sources unpatched until the documented second command runs.
- Retired and deleted: `Vendor/` (the unused upstream Python, contrib
  and test tooling goes with it), `subtree.yaml`, the
  `swift-plugin-subtree` dev dependency, and `Scripts/vendor-sync.sh`.
- Provenance lives in a committed `vendir.lock.yml`: the commit the
  `v31.0` tag resolved to.
- A CI job keeps the vendored trees honest: it verifies the upstream URL
  and release-tag-to-lock identity, then the locked sync plus the patches
  must leave a scoped status check empty.
- The five `Development/Patches/bitcoin/*.patch` files apply cleanly on
  every sync. Upstream drift under a patch stops `git apply` with an error. It never
  leaves stale bytes silently in place.
- No file in a vendored folder is a hand-kept copy of an upstream file.

## 2. Scope

**In scope:** `vendir.yml`, `vendir.lock.yml`,
`.github/workflows/vendir-check.yml`; the deletions listed above; the
five `.patch` files (target paths only) and the move of the maintained
patch artifacts from `patches/` to `Development/Patches/`; two forwarding
headers; the test-data layout and its three lookups in
`Tests/BitcoinTests/Models/`;
`Package.swift` (drop the plugin dependency; license-file `exclude:`s);
`.gitignore`, `.gitattributes`; `AGENTS.md`, `SECURITY.md`,
`Development/Patches/README.md`, `Development/Patches/UPSTREAMING.md`,
`Development/Patches/bitcoin/cmake-ios-library-build.md`,
`Development/Patches/bitcoin/tvos-execvp-feasibility.md`,
`Development/constitution.md`, `Development/README.md`,
`Development/Guides/{ci,demo-apps,bumping-bitcoin-core}.md`,
`Projects/README.md`, `Projects/AGENTS.md`, `.github/AGENTS.md`,
`Development/ADRs/0006-unattended-runs-never-bypass-tor.md`,
`Development/Specs/005-reliable-clones/research.md`,
`Development/Roadmap/phase-10-vendir-migration.md`; this spec and ADRs
0010–0012; the regenerated `Development/Specs/README.md` and
`Development/ADRs/README.md` indexes. PR 1 also carries the reviewed
agent-guidance restructuring, including the artifact-first Xcode-editing
policy reversal; call that out explicitly in the PR description rather
than presenting it as vendoring work.

**Out of scope (with owners):**

- Upstream content changes. Every synced byte is upstream at the pinned
  ref, apart from the five declared patches.
- Pruning upstream headers by usage. `src/**/*.h` stays a type-level
  pattern, because which headers a build reads varies by platform.
- The merge ruleset. `vendir-check.yml` reports visibly but joins no
  required set without a maintainer decision.
- Updater automation. A bump stays a manual `ref:` edit, sync, and PR.

## 3. Technical Context

`subtree.yaml` held 12 extraction rules over one upstream
(`bitcoin/bitcoin @ v31.0`, committed mirror under `Vendor/bitcoin`).
vendir 0.47.0 is installed locally, sets the `minimumRequiredVersion`
floor, and is the version CI pins. The CI job runs on `ubuntu-latest`
because the job needs the image's full git/curl environment for a large
network fetch; it is not a size-constrained Docker build. Authentication
uses `github-git-auth` for the ~250 MB fetch (005's throttle research).
No product Swift or C++ behavior changes. Verification is tree parity plus
the existing build and test matrix.

## 4. Constitution Check

- **Principle I** (Scope, upstream alignment, local-patches discipline):
  satisfied. Same upstream and same release (v31.0), pinned by tag in
  `vendir.yml` and by resolved commit in `vendir.lock.yml`. Patches are
  re-applied on every sync to freshly copied files, so a patch that
  stops applying fails the sync. The Constitution 2.4.0 amendment that
  landed in T019 names the two commands and adds the reproducibility
  requirement the CI job enforces.
- **Principle II** (C++ interop): satisfied. No vendored C/C++ source
  changes. The kernel's public C header reaches Swift through a
  forwarding header instead of a duplicate, so the declarations Swift
  imports are the ones the library is compiled from.
- **Principle III** (Node lifecycle): not applicable. The
  restart-enabling patches carry over byte-identical.
- **Principle IV** (API surface): not applicable. No public API change.
- **Principle V** (Spec-first & TDD): satisfied. The test seam for
  repository tooling is the parity check itself, promoted to CI by
  `vendir-check.yml`.
- **Principle VI** (Cross-platform CI): satisfied. The new job runs on
  Linux and authenticates its fetch through the existing
  `github-git-auth` action; the Tier 1 matrix is untouched.
- **Principle VII** (Open source): satisfied. Each upstream license text
  is synced into the folder of the code it covers, with a matching
  `Package.swift` `exclude:`.

## 5. Design

**Sync.** `vendir sync` processes `vendir.yml`'s `directories:` in the
order written. The first entry is the only network fetch: tag `v31.0`,
`depth: 1`, `skipInitSubmodules`, filtered by `includePaths` to C/C++
sources, license texts, three JSON test files, and three build-setting
templates. Every later entry is a `directory:` copy out of that folder.
`cat Development/Patches/bitcoin/*.patch | git apply -` writes the ordered
patch series directly onto `Sources/`. Concatenation is required: separate
patch-file arguments can leave earlier patches written after a later
failure and their `--check` form can reject a legitimate dependent series,
while one input series is validated in memory and fails before any write.

**vendir.yml.** Eight `directories:` entries: the download, six source
trees, and the test data. The shape is ADR 0011's, chosen on fetch
arithmetic ([research.md](./research.md) §2).

| Destination | Copies from (under `.vendir-upstream/bitcoin`) | What |
|---|---|---|
| `.vendir-upstream/bitcoin` | `git:`, the only fetch | `src/**/*.{h,c,cc,cpp}`, license texts, test data, templates |
| `Sources/crc32c` | `src/crc32c` | `{include,src}/**/*.{h,cc}` + `LICENSE` |
| `Sources/leveldb` | `src/leveldb` | six folders of `{h,cc}` + `LICENSE` |
| `Sources/minisketch` | `src/minisketch` | `{include,src}/**/*.{h,cpp}` + `LICENSE` |
| `Sources/secp256k1` | `src/secp256k1` | `{include,src}/**/*.{h,c}` + `COPYING` |
| `Sources/libbitcoinkernel` | the folder root | both `COPYING` files, `src/**/*.h`, and the kernel source list |
| `Sources/bitcoind` | the folder root | `COPYING`, the remaining `src/**/*.cpp`, `src/wallet/**/*.h`, `src/ipc/exception.h` |
| `Tests/BitcoinTests/Fixtures` | `test/functional/data` → `rpc/`, `src/test/data` → `blockfilters/` | three JSON files |

**Patterns.** vendir's matcher expands braces, so `{include,src}/**/*.{h,cc}`
is one line. Library entries copy from their own upstream subfolder,
which removes `newRootPath`. The kernel source list is the exception to
brevity: it stays one path per line and appears twice, included under
`Sources/libbitcoinkernel` and excluded under `Sources/bitcoind`,
because vendir has no way to say "this list, negated". A drifted entry
usually puts a file in both targets (duplicate symbols) or neither
(missing symbols), so the build reports it. One case stays silent: a file
upstream keeps on disk but removes from the library definition can continue
compiling here. The list follows upstream's own `bitcoinkernel` library
definition in `src/kernel/CMakeLists.txt`, plus the unconditional crypto
sources upstream puts in `bitcoin_crypto` and `clientversion.cpp`.
Conditionally built SIMD crypto sources stay outside the kernel list, and
`ctaes.c` rides the kernel slice because `aes.cpp` includes it textually.
The bump procedure below revalidates that mapping instead of trusting the
link result.

**Patches.** Each `.patch` carries this repository's paths
(`Sources/bitcoind/src/init.cpp`). `rpc-server-reset.patch` touches one
file in each Bitcoin target and still applies as one unit. Patch order is
the shell's glob order; the first dependent patch must add numeric prefixes
in the style of `git format-patch`. Every patch file must end with a
newline, and an apply error names the target file rather than the patch
file. Because patches run after the copy, the download folder stays
unpatched, and `git apply --check -p3
--directory=.vendir-upstream/bitcoin` tests one of
the current Bitcoin-target patches against untouched upstream at any time.
That strip level and directory are a precondition of the current paths, not
a universal rule: a future patch to a library slice needs the directory
that matches its upstream subfolder, or manual validation.

**Hand-written files.** vendir empties each destination before copying;
`ignorePaths` keeps the project-owned files in place. Every entry is a
literal file path. vendir copies a preserved local file over a colliding
upstream file without warning, so this override power stays explicitly
enumerated: adding a support file requires a recipe edit and a matching
release-bump probe edit in the same change. File-only glob entries were
considered for the wholly hand-written `include/` and `src/bridge/`
folders and rejected; exact enumeration costs little at this file count
and keeps the shadow probe one-to-one with the preserve set. Patched files
are deliberately not preserved: keeping their bytes across a sync would
hide a patch that no longer fits. One caveat remains: a future upstream
file landing at an `ignorePaths` destination would be shadowed by the
local one.

**No copies of upstream headers.** Two files that used to be duplicates
are hand-written forwarding headers whose only payload is an include of
the vendored upstream original. `Sources/libbitcoinkernel/include/
bitcoinkernel.h` includes `../src/kernel/bitcoinkernel.h`; its
predecessor was a full copy with one extra nullability annotation that
`libbitcoinkernel.apinotes` already declares. `Sources/leveldb/include/
leveldb/helpers/memenv/memenv.h` includes the real header four levels
up, so `dbwrapper.cpp`'s `<leveldb/helpers/memenv/memenv.h>` resolves
through the target's public header folder.

**Test data.** vendir cannot merge two source folders into one
destination, so the files land in `Fixtures/rpc/` and
`Fixtures/blockfilters/`, and the three lookups in the tests name the
subfolder. `Package.swift`'s `.copy("Fixtures")` keeps the structure.

**CI job.** `vendir-check.yml` runs on PRs and pushes to `main` that
touch `vendir*.yml`, `Development/Patches/bitcoin/*.patch`, a vendored
destination, `.gitignore`, `.gitattributes`, either local action it uses, or the
workflow, plus `workflow_dispatch`. `permissions: {}`
at the workflow level and `contents: read` on the job; `actions/checkout`
with `persist-credentials: false`, then `github-git-auth`. Before the
download, the job reads the recipe's ordered destination list, upstream
`url:` and `ref:`, and the lock's `sha:`; the destinations must exactly
match the expected upstream scratch directory, six output trees, and
fixture tree in order so a removed or renamed destination cannot leave an
uncompared committed tree behind. The URL must be exactly
`https://github.com/bitcoin/bitcoin.git`, and
`git ls-remote --exit-code <url> refs/tags/<ref>^{}` must print the locked
commit as the tag's single peeled result. The lock's `tags:` list is not
part of the invariant: vendir 0.47.0 derives it with `git describe`, which
chooses one tag when several point at the same commit
(carvel-dev/vendir#470), while a pull request could edit the list anyway.
Live upstream resolution is the authority. The lookup is itself a network
fetch step, so it runs through `retry-on-fetch-flake` separately from the
download. That names a
moved tag or a `ref:` edit whose lock was not regenerated before vendir's
shallow fetch can turn either into a checkout error or a false pass.
vendir is installed by `curl --retry` plus a hard-coded release
SHA-256, pinned at 0.47.0. The job carries `timeout-minutes: 15`, and the
verify command is split so that only network work is retried:
`vendir sync --locked` through `retry-on-fetch-flake` with
`cleanup-dirs: .vendir-upstream`; the wrapped command also removes
vendir's random `.vendir-tmp-*` staging directories before every attempt,
then the concatenated `git apply` command runs outside the retry wrapper.
The final comparison is this scoped status pipeline, using brace
expansion in bash or zsh:

```sh
git status --porcelain --ignored=matching --untracked-files=all -- \
  vendir.lock.yml \
  Sources/{bitcoind,libbitcoinkernel,crc32c,leveldb,minisketch,secp256k1} \
  Tests/BitcoinTests/Fixtures \
  | grep -v '/\.DS_Store$'
```

It must print nothing. `--ignored=matching` matters because plain status
output hides ignored files, while the path scope keeps the expected
`.vendir-upstream` scratch folder out of the result. `--untracked-files=all`
makes a stray file print by name rather than by folder. The `.DS_Store`
filter is output filtering, not a pathspec exclusion: Git's exclude
pathspec is unreliable with this mixed file-and-directory list. Do not gate
on the pipeline's exit code, because `grep -v` exits 1 when it prints
nothing. The workflow captures status first, filters with `|| true`, and
then tests whether the captured text is empty:

```sh
out=$(git status --porcelain --ignored=matching --untracked-files=all -- \
  vendir.lock.yml \
  Sources/{bitcoind,libbitcoinkernel,crc32c,leveldb,minisketch,secp256k1} \
  Tests/BitcoinTests/Fixtures) || exit 1
out=$(printf '%s\n' "$out" | grep -v '/\.DS_Store$' || true)
[ -z "$out" ] || { printf '%s\n' "$out"; exit 1; }
```

The executable destination list is deliberately limited to the recipe
header and the workflow so the local and CI checks cannot drift in meaning;
this plan is their design reference. Any change to the vendored destinations
must update every copy in the same commit.

**What the job does not check.** Reproduction cannot judge recipe intent:
if an author misspells a filter and commits both that mistaken recipe and
the output it produced, CI reproduces the mistake cleanly. Review of
`vendir.yml` remains the safeguard. The job also does not decide whether
upstream intended a file to belong to the kernel library, and it does not
probe every upstream path a preserved local file could shadow. Those are
release-bump checks below. The workflow intentionally has no schedule: it
is a freshness gate for changes to this repository, not upstream-update
monitoring.

**Bumping the pin.** A bump is a review procedure, not only a `ref:` edit.
The lasting home of the ordered procedure is
[`Development/Guides/bumping-bitcoin-core.md`](../../Guides/bumping-bitcoin-core.md).
The design reasoning stays here: a partial upstream review clone limits the
download to the tree structure plus the blobs a review actually reads; the
three build-setting templates, two source lists, and public kernel header are
the inputs most likely to require coordinated local changes; and the shadow
probe exists because a locally preserved file can hide a newly shipped
upstream file. The probe list is executable in the guide rather than copied
here. Any later `ignorePaths` change updates the guide's probe list in the
same commit, because adding or changing an `ignorePaths` entry can create
shadowing even without a release bump. `minimumRequiredVersion` is a floor,
not a pin: run the vendir version the workflow pins.

## 6. Implementation steps

The work was sliced as one design PR plus six implementation and closeout PRs,
all strictly sequential and all targeting `main`. Branches could be prepared
locally ahead of time, but a PR opened only after its predecessor merged. This
kept every opened PR inside the existing CI triggers, which select pull
requests targeting `main`, and avoided rebasing a parallel stack after squash
merges. The slices are coherent repository states rather than one PR per
task:

1. **Design realignment** — correct this spec, record ADR 0012, mark ADR
   0010 superseded, append the dated correction to ADR 0011, create the
   `Development/Guides/` operational guides, and land the reviewed
   agent-guidance restructuring. That restructuring is not vendoring
   work, but splitting it would require rewriting an already-staged review
   set; the PR description must name it and the artifact-first Xcode-editing
   policy reversal explicitly.
2. **Header-copy cleanup** — replace the two hand-copied upstream headers
   with forwarding headers and delete the unused duplicated build-setting
   headers, while the existing script continues to perform a valid old-style
   sync.
3. **Fixture layout cleanup** — sync the three JSON fixtures into
   `Fixtures/rpc/` and `Fixtures/blockfilters/`, update their lookups, drop
   the unused fourth fixture, and remove the flattening fixup from the old
   script.
4. **Byte-preserving `vendir.yml` rewrite** — filter the download, copy
   libraries from their own upstream subfolders, use brace patterns for
   source selection, keep `ignorePaths` as literal file paths, update the
   instruction documents that depended on a Git checkout, and prove the
   copied tree does not change.
5. **Patch relocation and script retirement** — rewrite the patches to
   `Sources/...` paths, move them under `Development/Patches/`, delete
   `Scripts/vendor-sync.sh`, and update the operational documents that
   would otherwise still name it.
6. **CI freshness check** — add `vendir-check.yml` and its workflow
   inventory entry.
7. **Closeout** — finish explanatory documentation, validation reporting,
   roadmap/spec status, and generated indexes.

[tasks.md](./tasks.md) maps the tasks to those PRs and records the checkpoint
that must be true before the next PR opens.

## 7. Verification

Already true on `main` from the first three migration phases:

- [x] `Vendor/`, `subtree.yaml`, and the `swift-plugin-subtree` dependency
      are gone
- [x] `vendir.lock.yml` pins the commit `v31.0` resolves to, `6574cb40`

End-state checks earned in the ordered PRs:

- [x] `vendir sync` plus the ordered patch step reproduces the six
      source trees and the test data byte for byte (the scoped status check
      shows nothing under those paths)
- [x] `vendir sync --locked` plus the ordered patch step reproduces that
      tree in CI after the upstream identity check, and `vendir-check.yml`
      passes on a GitHub runner
- [x] Every `Development/Patches/bitcoin/*.patch` passes `git apply --check -p3
      --directory=.vendir-upstream/bitcoin` against the untouched download
      and `git apply -R --check` against `Sources/`
- [x] `Scripts/vendor-sync.sh` is gone, and a bare `vendir sync` is the
      whole copy step
- [x] `swift build --build-tests` and the non-embedded package tests pass in
      default and `wallet` configurations after the build-affecting slices
- [x] The existing PR matrix passes with the forwarding headers and fixture
      layout: macOS tests including the isolated embedded-node suite, iOS,
      visionOS, tvOS, Linux Docker, DocC, and Tuist demo apps

## 8. Risks and mitigations

- **Fetch size.** Released vendir fetches every ref shallowly for a
  named tag (carvel-dev/vendir#453 is unshipped at 0.47.0), about 250 MB
  per sync. A local sync takes about 30 seconds. CI authenticates the
  fetch and bounds it with `github-git-auth`'s low-speed settings.
  Filtering the download saves disk, not transfer.
- **Forwarding headers reach outside the public header folder.** This
  holds while the package is built from source, which is the only way
  it ships. Packaging the headers alone into a binary framework would
  need real copies again.
- **A hand-written file outside `ignorePaths` is deleted by a sync.**
  `git status` shows the deletion, and the CI job fails on it.
- **Shadowed files.** The bump procedure probes them; the normal CI job
  does not. An unreviewed bump can therefore preserve a local file over a
  new upstream file.
- **Patch paths name this repository's folders.** A patched file that
  upstream moves between the two Bitcoin targets needs its patch path
  edited; `git apply` stops with an error when that happens.
- **Contributors need the vendir binary.** `brew install
  carvel-dev/carvel/vendir`; CI installs the pinned, hash-checked one.
- **The job is advisory.** It joins no required check without a
  maintainer decision, and its path filter would leave a required check
  pending on PRs that touch none of its paths.

## 9. Deferred work

- **GPG verification of the signed `v31.0` tag.** vendir's verifier
  still runs the frozen `x/crypto/openpgp` (carvel-dev/vendir#456
  unshipped); a CI-side `git verify-tag` against a committed keyring is
  the candidate follow-up.
- **Updater automation.** A bump stays `ref:` + sync + PR.
- **`vendir-check.yml` in the merge ruleset.** A maintainer decision;
  the path filter needs an always-run variant first.

## 10. Division of labor

Solo-maintainer infrastructure work. The seven PRs land strictly sequentially
rather than as a parallel stack: the repository's workflows test pull
requests targeting `main`, and sequential targeting preserves that pre-merge
evidence without changing CI behavior. The reference implementation and the
archived check-script experiment are evidence inputs, not merge candidates.
