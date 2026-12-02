---
adr: 0011
title: A single git-sourced upstream checkout feeds all vendir directory slices
status: Accepted
date: 2026-11-16
supersedes: []
superseded_by: null
---

# 0011 — A single git-sourced upstream checkout feeds all vendir directory slices

## Context

vendir performs one network fetch per `git:` contents entry with no
cross-entry object cache (carvel-dev/vendir#101), and released versions —
including v0.47.0 — fetch *every* remote ref shallowly for a named tag
(carvel-dev/vendir#453's targeted fetch is merged on a branch but
unshipped). `bitcoin/bitcoin` carries ~715 refs, so a single fetch is a
several-hundred-MB pack. This repository has seven slice destinations;
the sibling `swift-secp256k1`'s canonical shape — one `git:` entry per
destination — would download the same pack roughly seven additional
times per sync.

## Decision

`vendir.yml` holds exactly one `git:` contents entry: `bitcoin/bitcoin`
at the pinned tag into `.vendir-upstream/bitcoin`, listed first (vendir
syncs directories in config order). Every destination — the six source
targets and the test fixtures — is a `directory:` contents slicing a
filtered subset of that checkout; `newRootPath` re-roots the vendored
libraries. The checkout is gitignored scratch that also serves as the
`git apply --check` validation tree `Development/Patches/UPSTREAMING.md`
documents — pristine only between the fetch and patch stages of each sync (a
finished run leaves patched bytes; re-running `vendir sync -d
.vendir-upstream/bitcoin` restores the pristine tree for validation).
Because the cache entry is itself a `git:` source, `vendir.lock.yml`
records the real upstream commit SHA — so the CI gate's ref↔lock
resolution check keeps its meaning.

## Alternatives considered and rejected

One `git:` entry per destination (the canonical vendir shape, used by
the sibling). Rejected on fetch economics: ~7 extra multi-hundred-MB
fetches per sync; the sibling's upstreams total ~25 MB. An `http:`
tarball of the release (~15 MB per sync). Rejected on provenance: the
lock would pin a tarball sha256 rather than a commit, the ref↔lock CI
check could not re-resolve the tag to a commit, and GitHub-generated
archives have changed checksums before (the 2023 `git archive`
compression change). A script-managed clone plus a provenance sidecar —
`swift-openssl`'s older shape. Rejected as superseded by the git-sourced
cache: the lockfile *is* the sidecar, and plain `vendir sync` remains
meaningful.

## Correction, 2026-11-26

As first written this record described the mechanism ADR 0010 then planned:
`newRootPath` re-rooted the library slices, the checkout was pristine only
between the fetch and patch stages, and patch validation re-established a
pristine tree through `vendor-sync.sh`. ADR 0012 changed that mechanism,
effective with the migration's implementation tasks; until they land, the
script and the checkout-stage validation this record first described remain
the operational truth. In the end state, the
download is filtered at fetch time, library entries copy from their own
upstream subfolders without `newRootPath`, patches apply only to copied files
under `Sources/`, and `.vendir-upstream/bitcoin` is never patched. Patch
validation therefore uses `git apply --check -p3
--directory=.vendir-upstream/bitcoin` against that untouched filtered
download; work needing the full upstream tree clones the pinned tag
separately. The durable decision stands: one git-sourced download feeds every
local copy, and the lock records the resolved commit.

## Correction, 2026-12-01

The T018–T020 implementation completes the tasks referenced above:
`Scripts/vendor-sync.sh` is deleted, the patch artifacts live under
`Development/Patches/`, patches apply only to copied files under `Sources/`,
and `.vendir-upstream/bitcoin` is never patched. The transitional sentence in
the 2026-11-26 correction — "until they land, the script and the
checkout-stage validation this record first described remain the operational
truth" — therefore now describes history, not the operational state. Patch
validation uses the untouched filtered download as the end state described.
The durable decision is unchanged.

## Consequences

A sync costs one fetch plus local copies; the lockfile keeps real commit
provenance. Patch validation uses the untouched filtered download through
the `-p3` commands `Development/Patches/UPSTREAMING.md` documents; work
needing the full upstream tree clones the pinned tag separately.
`.vendir-upstream/` is disposable — deleted state, not vendored state.
When a vendir release ships targeted fetch (#453), the pack
shrinks further with no config change beyond a version bump.
