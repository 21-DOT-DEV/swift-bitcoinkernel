# Research — 006 · Migrate Bitcoin Core vendoring from subtree extraction to vendir

Evidence and rejected alternatives for [the plan](./plan.md); ordered work
in [tasks.md](./tasks.md). Blueprint repo: `21-DOT-DEV/swift-secp256k1`
spec `Development/Specs/002-vendir-migration` (read in full — `plan.md`,
`research.md`, `tasks.md` — before this file was written; its decisions were
re-derived, not copied, because this repository's shape differs on every
axis the sibling's choices depended on).

## 1. Vendir vs. keeping the subtree stack

**Vendir, with the committed `Vendor/` mirror deleted.** The subtree stack
costs a 53 MB mirror of the *entire* upstream repo — 2,920 tracked files —
to feed extraction rules that pull ~14 MB of it into `Sources/`; the rest
(363 Python scripts, `contrib/`, `test/functional/` drivers, `.github/`,
Qt assets) is dead weight in every clone. `subtree.yaml` extraction is a
maintainer-local step with no lockfile: the only recorded provenance is
the `commit:` field naming the *tag object* SHA and whatever the squash
commit trailer captured. The sibling repo reached the same conclusion for
its five small vendored inputs. Alternatives considered:

- **Keep subtree + `swift-plugin-subtree`** — rejected: the plugin is an
  in-house dev tool whose value was never CI-integrated here (no subtree
  workflows exist to port); vendir provides declarative config, a
  committed lock, and a maintained upstream.
- **Upstream-style committed `git subtree` mirror retained as the
  source-of-truth** — rejected: Bitcoin Core itself keeps `src/leveldb`
  etc. as committed subtrees because Core developers patch *inside* them
  and the changes flow upstream (bidirectional). This repository is a
  one-directional consumer: local diffs live as `.patch` artifacts in
  `Development/Patches/`, applied downstream of extraction. A mirror earns nothing a
  gitignored download can't provide.

## 2. Fetch shape — one `git:` download + `directory:` slices

**Single `git:` contents entry into `.vendir-upstream/bitcoin`; every
extraction destination is a `directory:` slice of that filtered download.**
Decided by vendir's fetch internals, verified in the v0.47.0 source:

- Each `git:` contents entry performs its own fetch; there is no
  cross-entry object cache (carvel-dev/vendir#101).
- For a named tag, released vendir still fetches *every* ref shallowly —
  `remote.origin.tagOpt --tags` plus shallow fetch flags — so "one tag"
  pulls bitcoin/bitcoin's ~715 refs ≈ a several-hundred-MB pack
  (carvel-dev/vendir#453's targeted fetch is not in any release,
  including today's v0.47.0 which is installed locally and sets the
  `minimumRequiredVersion`).
- `directories[]` sync in config order; `directory:` sources copy local
  paths (fields verified: `path`, `directory.path`, `includePaths`,
  `excludePaths`, `ignorePaths`, `legalPaths`, `newRootPath`).
- `includePaths` on the `git:` entry filters what the download folder
  keeps, and a `directory:` source may point at a subfolder of it
  (`.vendir-upstream/bitcoin/src/leveldb`), which removes `newRootPath`
  from the library entries. Both verified by sync at 0.47.0.

That rules the sibling's canonical "one `git:` per destination" out by
arithmetic: ~8 destinations × a several-hundred-MB pack per sync. The
Swift-ecosystem precedent for a GB-scale C/C++ upstream agrees:
`apple/swift-crypto`'s `scripts/vendor-boringssl.sh` (substantially adapted
from `grpc-swift`) clones the upstream once into a temp dir, wipes the
destination, copies a `PATTERNS` subset, applies committed `.patch` files,
then runs post-copy fixups — clone-once-slice-locally is the shape every
mature consumer of a huge C/C++ tree converges on. `swift-openssl`
implemented the same inside vendir (clone → slices) with a wrapper
executable and a provenance sidecar; ours is leaner because the download
entry itself is a `git:` source, so `vendir.lock.yml` records the real
upstream commit SHA natively — no sidecar needed. The download folder
also participates in patch validation, the role `Vendor/bitcoin` used
to fill, but its state depends on the migration phase: the transitional
`vendor-sync.sh` patches it before slicing, so pristine validation uses
a fresh clone; after the patch relocation it is never patched and stays
untouched upstream at all times. Alternatives:

- **~8 `git:` entries, one per destination** — the sibling's shape;
  rejected on fetch economics (their total upstream is ~25 MB across five
  small repos).
- **`http:` tarball cache + slices** — ~15 MB per sync but provenance
  degrades to a tarball sha256: the CI gate could no longer re-resolve the
  named ref to a commit, and GitHub-generated archives have changed
  checksums historically (the 2023 `git archive` compression change).
  Apple's scripts pin by *revision* for the same reason.
- **GitHub REST archive + `gh`** — same tarball problem plus an API quota
  the git protocol doesn't carry.

## 3. Patch lifecycle — re-apply after the copy, never `ignorePaths` for diffs

**Patched files sync fresh, and the ordered patch series runs
after `vendir sync`, directly onto `Sources/`.** vendir empties each
destination before copying, so patched bytes cannot ride the sync and
must be re-established. Re-applying patch files is the only model with
packaging precedent:

- Debian `quilt`, RPM `%patch`, Gentoo `PATCHES`, Yocto `SRC_URI +=
  file://*.patch`, Bazel `http_archive(patches = [...])`, npm
  `patch-package`: every system that keeps divergence as patches applies
  them mechanically after fetching pristine source, and fails visibly
  when upstream drifts underneath.
- The constitution's requirement ("MUST reapply patches after every
  vendor sync; the sync MUST NOT silently drop them") is mechanical: a
  patch that no longer fits stops `git apply` and names the file.

**Where the patches apply: the copy, not the download.** vendir has no
patch or post-sync step (carvel-dev/vendir#250 is open), so a patch step
is a second command either way. Applying to the download between the
fetch and the copies forces three ordered stages and a script. In that
shape a bare `vendir sync` is destructive because it reverts the patched
download and the next copies silently lose the patches. Applying after
the copy leaves a bare `vendir sync` incomplete but recoverable: the
copied sources are unpatched until the documented second command runs.
The tools that copy an upstream into a different layout all patch the
copy:

- Apple's `scripts/vendor-boringssl.sh` (swift-crypto, swift-nio-ssl)
  copies a filtered subset into `Sources/CCryptoBoringSSL`, then runs
  plain `git apply`; its patch files carry `Sources/CCryptoBoringSSL/...`
  paths.
- Firefox's `mach vendor` applies `patches:` "after vendoring", with
  patch paths "relative to the vendor-directory rather than the gecko
  root directory".
- dfetch keeps patches relative to the vendored folder and has a
  separate `dfetch format-patch` command to convert one to upstream form.

Our analog of that conversion is `git apply -p3`, which strips
`a/Sources/<target>/` back to upstream's `src/...`. Both Bitcoin targets
sit three path parts deep, so one strip level serves every current patch,
including `rpc-server-reset.patch`, which spans the two. That is a
precondition, not a universal property: a future patch to a library slice
needs a different `--directory` targeting the slice's upstream subfolder —
for example `--directory=.vendir-upstream/bitcoin/src/leveldb` — because no
strip level can add back the `src/` component the copied path dropped.

`ignorePaths` for patched files was rejected: preserving committed
patched bytes across the sync makes a rotten patch invisible. It remains
correct for files that are project-owned with no upstream counterpart:
module-map stubs, build-setting headers, the Swift bridge sources, the
apinotes file, and the two forwarding headers (§4). Two empirical
constraints shaped the literal-path decision and would constrain any
future pattern: an `ignorePaths` glob must match files only, because
vendir aborts on a directory match, and preservation carries
working-tree bytes, so it cannot resurrect a file already deleted.

## 4. Layout — two shapes vendir can't express, removed instead of fixed up

vendir's managed `directories[].path`s may not overlap, and a `path: .`
contents entry is exclusive to its directory. Two shapes in the
subtree-era layout therefore could not come from a sync alone. Both are
changed so that no post-sync step exists:

- **Test data.** The JSON files live in two upstream folders
  (`test/functional/data/` and `src/test/data/`) and used to land flat
  in `Tests/BitcoinTests/Fixtures/`. In the target layout they sync into
  `Fixtures/rpc/` and `Fixtures/blockfilters/` through two contents
  entries, and the three test lookups name the subfolder. `rpc_psbt.json`
  was synced but read by no test, and is dropped. Syncing is worth keeping: the two
  `rpc_` files are upstream's own expected RPC output, so refreshing
  them at each bump is what lets the decode tests notice a changed
  shape. The same advice comes from Wycheproof's README ("setting up
  automation to track changes"), and btclib-benchmarks issue 404
  documents hand-copied vectors falling behind unnoticed.
- **`memenv.h`.** Upstream ships `src/leveldb/helpers/memenv/memenv.h`
  only; `dbwrapper.cpp` includes `<leveldb/helpers/memenv/memenv.h>`,
  which upstream resolves from `src/` and this package must resolve
  from LevelDB's public header folder. The file at
  `Sources/leveldb/include/leveldb/helpers/memenv/memenv.h` is a
  hand-written forwarding header, not a copy, so it cannot go stale and
  needs no `cp`.

The same treatment applies to a third file that predates the migration:
`Sources/libbitcoinkernel/include/bitcoinkernel.h` was a full copy of
`src/kernel/bitcoinkernel.h` with one added nullability annotation,
kept across syncs by `ignorePaths`. A stale copy would have Swift call
C functions as the old release declared them, which nothing detects at
compile time. The reference implementation makes it a forwarding header,
and the annotation it carried is already in `libbitcoinkernel.apinotes`.
Apple's vendoring script never hand-keeps such copies either: it deletes
and regenerates its public header folder on every run.

Verified on the reference implementation: a macOS `swift build
--build-tests` plus the kernel test suite, the wallet-trait variant, and
an iOS `xcodebuild` build all pass with both forwarding headers, and the
compiler's dependency records show Swift reaching the vendored header
through the forwarding line.
The build reads public headers in place; no build product holds a copy.

## 5. CI check — re-run the sync and require no difference

**One workflow, no check script.** The industry-minimum gate for
committed vendored files is "regenerate and diff": Kubernetes'
`hack/verify-vendor.sh` re-runs its vendoring script and fails on any
difference, OpenShift runs `make vendor && git diff --exit-code`, and
Firefox's `vendor-verify` job re-vendors at the pinned revision and
requires a match. Apple's swift-crypto runs none. Because the sync here
is two plain commands, the workflow can run them directly:

- `vendir sync --locked`, then the ordered patch series `cat
  Development/Patches/bitcoin/*.patch | git apply -`, then a scoped and filtered
  `git status --porcelain --ignored=matching` must print nothing.
  Plain `git status --porcelain` hides ignored files by design; the scoped
  ignored-file mode closes that hole without reporting the expected
  `.vendir-upstream` scratch folder. `git status` is used because
  `git diff --exit-code` ignores untracked files, a documented gap in
  this pattern.
- **Upstream identity.** The lock pins the commit, but vendir 0.47.0 does
  not by itself name the two important drift cases. A miniature local
  probe showed that a re-pointed tag made the depth-1 locked sync fail at
  checkout with `fatal: unable to read tree`, while changing the recipe's
  `ref:` without regenerating the lock exited zero. The workflow therefore
  compares `git ls-remote --exit-code <url> refs/tags/<ref>^{}` with the
  lock before syncing and pins the one expected upstream URL in the
  workflow itself. `--exit-code` makes a contacted-but-missing peeled ref
  exit 2 instead of producing successful empty output. The same probe also
  requires the recipe's ordered destination list to equal the expected
  upstream scratch directory, six output trees, and fixture tree; without
  that check, deleting or renaming a destination could leave an old
  committed tree outside vendir's sync scope and falsely pass the status
  comparison.
  The lock's `tags:` list is not authoritative: vendir derives it with
  `git describe`, which chooses one tag when several point at the same
  commit (carvel-dev/vendir#470, with tag-selection control merged but not
  in a released vendir), and the list is editable repository content rather
  than a security boundary. The live peeled-tag comparison is the
  invariant. The March 2025 `tj-actions/changed-files` compromise is the
  broader warning about mutable tags, although this repository does not
  execute newly tagged upstream code automatically.
- **Config typos.** vendir ignores unknown keys silently. A misspelled
  filter usually changes which files are copied, but if the same mistaken
  recipe generated the committed output, locked reproduction passes.
  Recipe review remains the safeguard; the workflow does not pretend that
  reproduction proves intent.
- **Shadowed files.** A new upstream file landing at an `ignorePaths`
  destination is the one case the comparison cannot see. It is a bump
  review check, not a claim the normal workflow makes.

An earlier design put five named checks in a `Scripts/vendir-check.sh`
(key allowlist, tag resolution, recipe replay, shadow probe, dual-list
equality), following the sibling repository, whose version runs to
about 2,000 lines of shell including its own tests; this repository's
archived experiment was 1,596 lines without that test harness. It was
dropped: the replay and a small amount of upstream-identity validation
are workflow steps, ordinary source-list drift is usually loud at link
time, and the shadow and upstream-membership reviews belong to the bump
procedure rather than a permanent check script.

**Authentication is required, not optional**: the fetch is ~250 MB,
anonymous shared-IP github.com throttling is documented in 005's
research, and `github-git-auth` exists in-repo. vendir clones with the
system git and inherits the environment, so the header the action
writes to `~/.gitconfig` applies. The download step retries through
`retry-on-fetch-flake` with `.vendir-upstream` cleanup; the comparison
step never retries. The workflow has no schedule: GitHub documents that
scheduled runs can be delayed or dropped and are disabled in inactive
public repositories, and this check is a change gate rather than update
monitoring.

## 6. Lock semantics — annotated tag vs. peeled commit

`subtree.yaml`'s `commit: 84b62e1e8dbc9bbb393d0cb50c863b161b378f35` is the
*v31.0 tag object* (annotated, signed). `vendir.lock.yml` records what it
checked out — the peeled commit — so the two SHAs legitimately differ for
the same tree. To compare by hand, use the peeled form:
`git ls-remote … refs/tags/v31.0^{}` equals the lock's `sha:`, and the
bare `v31.0` ref does not. `depth: 1` stays because the locked SHA is the
tag tip while the tag is intact. If the tag moves, that same shallow shape
can make the locked commit unreachable and fail as a checkout error, which
is why the workflow resolves the peeled tag before syncing instead of
calling that failure a flake.

## 7. Measured facts (local, at spec time)

- `Vendor/bitcoin` tracked: ~50 MB, 2,920 files (`git ls-files`), ~53 MB
  on disk; contains 363 `*.py` plus contrib/test tooling nothing
  extracts.
- `vendir version` locally: `0.47.0` (released 2026-11-16) —
  `minimumRequiredVersion` floor; sibling spec targeted 0.46.2.
- Destinations: 8 `directories[]` entries — 1 `git:` download + 6 source
  trees + 1 test-data entry with two contents.
- Sync time: about 30 seconds locally for the full `vendir sync`,
  fetch included. The download folder is 22 MB filtered, against
  177 MB for the full checkout with its `.git`.
- Committed files the macOS build never read, from the compiler's
  dependency records: three hand-written headers (two copies of a
  `bitcoin-config.h` that nothing includes, and `bitcoind`'s duplicate
  `bitcoin-build-info.h`), which PR 2 deletes. Upstream headers are almost
  all read, so `src/**/*.h` is already tight.
- Preserve set (`ignorePaths`): literal paths everywhere. File-only globs
  for the wholly hand-written folders (`include/*` in both Bitcoin
  targets, `src/bridge/*`) were considered and rejected because vendir
  silently lets a preserved local file override a colliding upstream file;
  exact enumeration keeps the release-bump shadow probe one-to-one with
  the preserve set. The entries cover the four library module maps, the
  two generated-from-template headers (`crc32c_config.h`,
  `port_config.h`), the kernel's two `bitcoin-build-*.h` files, the
  `memenv.h` forwarding header, the two Bitcoin targets' hand-written
  `include/` files, and the `src/bridge/` files.
- Upstream license files present at v31.0: `COPYING` (repo root +
  `src/secp256k1/` + `src/crypto/ctaes/`), `LICENSE` (`src/crc32c`,
  `src/leveldb`, `src/minisketch`) — each rides its slice with a
  matching `Package.swift` `exclude:`.
- Copy staging cost: vendir copies each `directory.path` into staging
  before filtering. Measured at about one second per entry against the
  full 177 MB checkout, and less against the filtered folder.

## 8. Cross-reference — swift-openssl's generation machinery (PR 16)

`21-DOT-DEV/swift-openssl` PR 16 runs a `VendirSync` Swift tool: a manual
`git clone` into `.vendir-cache/` (not a vendir `git:` entry),
`directory:`-only slices, then `git checkout HEAD --` over a 104-path
`scripts/vendir-preserve.txt` manifest. Its `--regenerate` mode runs
OpenSSL's own `./Configure` + `make` (with `SOURCE_DATE_EPOCH` pinned)
inside the cache to reproduce ~100 configure-generated artifacts —
including most of `providers/implementations/**`, which upstream ships
only as `.c.in` templates — and a `lastRegenSha` field in
`vendir-upstream.json` trips when the upstream sha moves without a
regenerate.

**Generation rejected at our scale.** Verified against the v31.0 cache:
the committed `crc32c_config.h` is straight `#cmakedefine01`
substitution of `src/crc32c/src/crc32c_config.h.in` with arm64 answers
baked (`HAVE_ARM64_CRC32C 1`); `port_config.h` is substitution of
`src/leveldb/port/port_config.h.in` plus a hand-appended
`LEVELDB_IS_BIG_ENDIAN` block the template does not contain — even a
cmake-driven regenerate could not reproduce it verbatim. The remaining
config headers (`bitcoin-build-{config,info}.h`, `bitcoind.h`) are
SPM-adapted substitutes upstream's build system never
produces. Regeneration would add a sync-time cmake dependency whose
host-specific probe answers re-derive what the committed files already
record.

**Kept from it: the templates.** The hand-written build-setting
headers derive from three upstream templates:
`src/crc32c/src/crc32c_config.h.in`, `src/leveldb/port/port_config.h.in`
and `cmake/bitcoin-build-config.h.in`. The download filter keeps all
three in `.vendir-upstream/bitcoin`, but the download is not the release
review archive: sync replaces it, and its filter excludes some file types
a hidden-file probe must see. A partial clone is the better review input.
Validated against github.com, `git init` plus a depth-1
`--filter=blob:none` fetch of `refs/tags/v31.0` downloaded 105.53 KiB of
tree objects and could list `src/kernel/CMakeLists.txt`,
`src/crypto/CMakeLists.txt`, and all three templates; blobs are fetched
lazily only for paths the reviewer diffs. The bump procedure therefore
fetches the old and new tags into that throwaway review clone instead of
relying on the sync download.

**Not taken: the restore-from-HEAD manifest.** `git checkout HEAD --`
always lands committed bytes; `ignorePaths` carries working-tree bytes.
The two are equivalent at this file count, and the locked sync plus
clean-status check catches stale working-tree bytes anyway.

## 9. Delivery shape — design first, then six sequential implementation PRs

**Design first.** Substantial tooling changes are normally reviewed as design
before implementation: Kubernetes Enhancement Proposals move to
`implementable` before implementation starts, and Rust's RFC process can
reject implementation PRs that arrive without the RFC. This repository's
equivalent artifact is the corrected Spec 006 set, so the first PR is
documentation and decision records only. It is not a waterfall step: the
reference implementation already exists as proof, and the design PR records
what that proof taught.

**Small means coherent, not one task per PR.** Linux's patch guidance asks
for one logical change per patch, permits explicit dependencies, and expects
the tree to build and run after each patch. Google, GitHub, and Microsoft's
review guidance all prefer small focused changes without treating line count
alone as the unit. Applied here, forwarding headers, fixture layout, the
byte-preserving `vendir.yml` rewrite, patch relocation, CI, and closeout are
separate slices. Splitting them further creates diffs that are smaller but
not independently valid states. The review-size guidance in the task
template therefore yields to coherence here: PR 1 is prose-only and PR 2 is
deletion-dominated, while the implementation slices remain independently
valid repository states.

**Sequential, not stacked.** GitHub now documents stacked PRs and LLVM
recommends dropping target-branch restrictions when a project uses them, but
Thoughtworks keeps the technique in "Caution" because it can substitute for
real decomposition. This repository's existing workflows run pull requests
only when they target `main`; a parallel stack targeting predecessor branches
would therefore lose the package, Docker, and Tuist evidence unless the
workflow triggers were broadened first. Since the decomposition already makes
each PR independently reviewable and a solo maintainer does not need parallel
review lanes, the series lands strictly sequentially against `main` instead.

**Validation depth.** LLVM and Kubernetes expect meaningful local
verification before submission; Google and AWS make the complementary point
that expensive or environment-specific tests belong in automated pre-merge
gates when local duplication creates too much friction. GitHub's
`pull_request` workflows also test the proposed merge ref, which a local
branch build does not exactly reproduce. The selected policy is therefore
risk-tiered: broad local package build/test evidence for build-affecting
slices, exact sync replay for recipe slices, actionlint for workflow slices,
and the existing full platform/application matrix in pre-merge CI.

## 10. Rejected performance idea — vendir's git-bundle cache

The archived check-script branch carried a promising operational idea: set
`VENDIR_CACHE_DIR` and `VENDIR_MAX_CACHE_SIZE` so vendir's git-bundle cache
would avoid repeating the large Bitcoin Core fetch. The mechanism exists in
vendir 0.47.0 — its git fetcher writes a bundle under
`.vendir-cache/fetcher/git-bundle/`, keyed by upstream URL — but validation
rejected the idea for this repository:

- Cold locked sync with the cache enabled: 29 seconds; warm locked sync with
  the 122 MB bundle present: 33 seconds. The two filtered output trees were
  byte-identical, so the comparison itself was valid.
- A probe that unbundled the cache and then ran the same shallow fetch still
  downloaded 42,844 objects in 35 seconds. After the same repository had real
  local refs from an ordinary fetch, the next fetch took 3 seconds and
  downloaded 1,044 objects.
- The mechanism explains the result: `git bundle unbundle` is plumbing that
  imports objects and prints the refs; it does not update the repository's
  refs. Fetch negotiation advertises "haves" from refs, so the imported
  objects are invisible to the following fetch. vendir also rewrites the
  122 MB bundle after every sync, which consumes the time the cache was
  meant to save.

The cache therefore is not documented as part of the sync. This does not
change the fetch-shape decision in §2; it only means each sync still pays the
large shallow fetch until a vendir release ships targeted fetch behavior.

## 11. Closeout verification — independent proof after landing

The closeout rechecked the landed implementation from upstream source objects,
repository Git objects, a disposable sync copy, and raw continuous-integration
logs. It did not treat the unmerged reference implementation or a green
checkmark alone as proof.

- **Upstream identity.** `git ls-remote --exit-code
  https://github.com/bitcoin/bitcoin.git refs/tags/v31.0^{}` printed
  `6574cb40869b96b9ffc79c19dc8f4e467d60f321`, the same commit recorded as
  `sha:` in `vendir.lock.yml`. This proves the release tag currently resolves
  to the locked commit; cryptographic verification of the signed tag remains
  deferred (§6 explains the signed-tag versus peeled-commit identity; plan §9
  records the deferral).
- **Kernel source selection.** At the pinned upstream commit,
  `src/kernel/CMakeLists.txt` names 69 unconditional `.cpp` files, the
  unconditional part of `bitcoin_crypto` in `src/crypto/CMakeLists.txt` adds
  17, and `clientversion.cpp` adds 1. The kernel positive list and bitcoind
  exclusion list in `vendir.yml` each contain those same 87 paths, with zero
  missing and zero extra entries. The four conditionally built SIMD sources
  stay outside the kernel list. `ctaes.c` is copied only because `aes.cpp`
  includes it textually; `Package.swift` excludes it as a separate compilation
  input.
- **Byte reproduction.** In a disposable clone, `vendir sync --locked`
  followed by `cat Development/Patches/bitcoin/*.patch | git apply -`
  reproduced all 791 output files with zero missing, zero extra, and zero
  different hashes. Including `vendir.lock.yml`, the comparison scope was 792
  paths. This proves reproduction, not selection intent; the upstream build
  metadata comparison above is the independent selection evidence.
- **Patch lifecycle and failure behavior.** Each of the five patches passed
  `git apply --check -p3 --directory=.vendir-upstream/bitcoin` against the
  pristine filtered download and `git apply -R --check` against the copied
  sources. In negative controls, one mutated byte in
  `Sources/libbitcoinkernel/src/validation.cpp` was reported by the scoped
  status check. With a later patch deliberately broken, concatenated input
  wrote zero files before failing, while separate patch-file arguments left
  five earlier-patch files written; a dependent two-patch control showed the
  same validation difference. Concatenation is therefore a correctness
  requirement, not a style choice.
- **Provenance and shadowing.** The 791 output files classify as 766
  unchanged upstream files (763 source or license files and 3 JSON fixtures),
  6 upstream target files patched by the five declared patch artifacts (one
  patch spans both Bitcoin targets), 14 project-owned support files, and 5
  project-owned generated stand-ins. The inventory found zero unexpected
  paths. The release-bump shadow probe against pristine v31.0 printed no
  upstream file at any literal `ignorePaths` destination.
- **Continuous integration.** `vendir-check.yml` passed as run
  `47094990671` on PR #109 and as run `47174501679` after the merge to
  `main`. In both raw logs, the steps through “Validate the recipe and
  upstream tag”, “Sync at the locked commit”, “Apply the vendoring patches”,
  and “Compare with the committed files” succeeded; the logs print
  `upstream tag v31.0 peels to locked commit
  6574cb40869b96b9ffc79c19dc8f4e467d60f321` and
  `vendored files reproduce from the pinned release`. The runner image was
  GitHub-hosted Ubuntu.
- **Pull-request matrix.** PRs #104, #106, #107, and #108 each had all 12
  checks green. PR #109 had all 22 checks green, including the vendir,
  workflow-lint, and action-self-test checks. In its macOS default job, the
  non-embedded test invocation passed, the isolated embedded-node invocation
  passed, and the job completed successfully after running documentation
  generation for both `Bitcoin` and `BitcoinKernel`.
- **Reference implementation.** Branch
  `006-VENDIR-MIGRATION-PLAIN-COMMANDS` is one unmerged commit,
  `9e0b8955a14b62f0e8bc49e3c4702405d4f93cc3`, based on
  `fe344ee6a6b05a67ab6e63f5cf2fb6eea103b40c`. Its scoped output tree and
  `main` each contain the same 791 file paths; only the two forwarding-header
  blobs differ because `main` adds include guards around the same forwarding
  include. The vendoring design therefore already landed in evolved form,
  and the branch remains forensic evidence rather than a merge source.

### Reproducing the closeout checks

Run these commands from a disposable clone or worktree, not the maintainer's
working tree: the sync rewrites the vendored output trees. Use vendir 0.47.0,
the version named in `vendir.yml`. Expected results are part of the proof; a
different count, a missing path, or a nonempty status list is a failure.

**1. Upstream identity.** Resolve the peeled release tag and compare it with
the lock:

```sh
git ls-remote --exit-code \
  https://github.com/bitcoin/bitcoin.git \
  'refs/tags/v31.0^{}'
# Expected: 6574cb40869b96b9ffc79c19dc8f4e467d60f321 refs/tags/v31.0^{}
```

**2. Kernel source selection.** Inspect Bitcoin Core's own build metadata at
the locked commit:

```sh
git clone --filter=blob:none --no-checkout \
  https://github.com/bitcoin/bitcoin.git /tmp/bitcoin-v31-check
git -C /tmp/bitcoin-v31-check checkout --detach \
  6574cb40869b96b9ffc79c19dc8f4e467d60f321
awk '/add_library\(bitcoinkernel/,/^\)/' \
  /tmp/bitcoin-v31-check/src/kernel/CMakeLists.txt |
  grep -c '\.cpp'     # Expected: 69
awk '/add_library\(bitcoin_crypto/,/^\)/' \
  /tmp/bitcoin-v31-check/src/crypto/CMakeLists.txt |
  grep -c '\.cpp'     # Expected: 17
grep -c '^  clientversion.cpp' \
  /tmp/bitcoin-v31-check/src/CMakeLists.txt   # Expected: 1
```

The resulting 87 logical paths are the kernel list. Normalize the `../` entries
in `src/kernel/CMakeLists.txt` relative to `src/`, then compare them with the
`src/*.cpp` positive list in the `Sources/libbitcoinkernel` entry of
`vendir.yml` and with the kernel exclusion list in the `Sources/bitcoind`
entry. Expected: zero missing and zero extra entries in both comparisons. The
conditional `sha256_arm_shani.cpp`, `sha256_avx2.cpp`, `sha256_sse41.cpp`, and
`sha256_x86_shani.cpp` entries are outside the unconditional list.

**3. Byte reproduction.** In the disposable repository copy:

```sh
rm -rf .vendir-tmp-* .vendir-upstream
vendir sync --locked
cat Development/Patches/bitcoin/*.patch | git apply -
git status --porcelain --ignored=matching --untracked-files=all -- \
  vendir.lock.yml \
  Sources/{bitcoind,libbitcoinkernel,crc32c,leveldb,minisketch,secp256k1} \
  Tests/BitcoinTests/Fixtures |
  grep -v '/\.DS_Store$'
```

Expected: the status pipeline prints nothing. Count the scoped output files:

```sh
find Sources/bitcoind Sources/libbitcoinkernel Sources/crc32c \
  Sources/leveldb Sources/minisketch Sources/secp256k1 \
  Tests/BitcoinTests/Fixtures -type f | wc -l   # Expected: 791
```

Including `vendir.lock.yml`, the comparison scope is 792 paths.

**4. Patch direction.** After the sync leaves the pristine filtered download
in `.vendir-upstream/bitcoin` and patches the copied sources:

```sh
for patch in Development/Patches/bitcoin/*.patch; do
  git apply --check -p3 --directory=.vendir-upstream/bitcoin "$patch" &&
    git apply -R --check "$patch" ||
    exit 1
done
```

Expected: exit zero for all five artifacts. The mutation control is to flip one
byte in `Sources/libbitcoinkernel/src/validation.cpp`, rerun the scoped status
pipeline above, restore the file, and rerun it. Expected: the file is reported
while mutated and the output is empty after restoration.

**5. Concatenation control.** Copy `Development/Patches/bitcoin/*.patch` to a
scratch directory, corrupt the final patch in the ordered series, and compare
two application forms in disposable trees:

```sh
cat scratch/*.patch | git apply -
git apply \
  scratch/ios-netif-guard.patch \
  scratch/logging-teardown-assertion.patch \
  scratch/main-function-guard.patch \
  scratch/rpc-server-reset.patch \
  scratch/shutdown-reset.patch
```

Run the two forms in fresh disposable copies after corrupting
`scratch/shutdown-reset.patch`, the final patch in the ordered series.
Expected: concatenated input validates the series before writing and leaves no
patched file behind after the final patch fails; separate patch-file arguments
write five files from the first four patches before the later failure. That
difference is why the documented command concatenates the series.

**6. Shadow probe.** Follow the clone-setup commands in
`Development/Guides/bumping-bitcoin-core.md` § "Create the upstream review
clone" with `old_ref=v30.0` and `new_ref=v31.0`, then run the literal probe
list in § "Probe for shadowed local files". Expected: every probe prints no
path.
