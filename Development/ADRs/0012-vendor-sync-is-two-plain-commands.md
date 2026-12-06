---
adr: 0012
title: The Bitcoin Core sync is two plain commands, with patches applied to the copied sources
status: Accepted
date: 2026-11-26
supersedes: [10]
superseded_by: null
---

# 0012 — The Bitcoin Core sync is two plain commands, with patches applied to the copied sources

## Context

ADR 0010 moved vendoring to vendir and made `Scripts/vendor-sync.sh` the
maintainer command. The script existed for three things vendir cannot do
in one pass: apply the five patch files then under `patches/bitcoin/` to the
downloaded checkout between the fetch and the copies, duplicate one
LevelDB header into a second location, and flatten four JSON test files
from two upstream folders into one. Each forced ordering the config
could not express, so a bare `vendir sync` discarded that ordering and
could copy unpatched sources, the checkout was left holding patched
files, and the planned CI gate had grown into a 1,596-line check script
before it landed. vendir has no patch or post-sync step
(carvel-dev/vendir#250 is open), so a patch step is always a second
command; the question was where it runs.

## Decision

The sync is `vendir sync` followed by
`cat Development/Patches/bitcoin/*.patch | git apply -`,
and the script is deleted. Concatenating the patch files is load-bearing:
`git apply` then reads one ordered patch series and validates it in memory
before writing, so a failure anywhere in the series writes nothing. Passing
the patch files as separate arguments does not have that meaning: a real
apply can leave earlier patches written after a later failure, while
`--check` can reject a legitimate dependent same-file series.
`vendir.yml` and `vendir.lock.yml` stay the authority ADR 0010 made them,
and ADR 0011's single download feeding local copies stands. Patches apply
after the copy, directly onto `Sources/`, so each
`.patch` carries this repository's paths (`Sources/bitcoind/src/init.cpp`)
and `git apply -p3` strips them back to upstream's. The download folder
`.vendir-upstream/bitcoin` is filtered at fetch time to source files,
license texts, the test data, and three build-setting templates, and is
never patched. The two layout fixups become config in different ways:
the duplicated LevelDB header is a hand-written forwarding header kept by
`ignorePaths`, and the test data syncs into `Fixtures/rpc/` and
`Fixtures/blockfilters/`. The kernel's public C header uses the same
forwarding-header treatment, although it was a preserved copy rather than
one of the original script fixups. Verification
is the same command with `--locked` followed by a scoped status check
that also reports ignored files. `.github/workflows/vendir-check.yml`
additionally verifies that the recipe's release tag still resolves
upstream to the locked commit before running that reproduction.

## Alternatives considered and rejected

Keeping the patch step before the copy (ADR 0010's shape). Rejected: it
is the only reason the sync needs three ordered stages, and the tools
that copy an upstream into a different layout patch the copy instead.
Apple's `vendor-boringssl.sh` in swift-crypto and swift-nio-ssl runs
`git apply` after its filtered copy with `Sources/...` paths in the
patch files, Firefox's `mach vendor` applies patches "relative to the
vendor-directory", and dfetch converts back to upstream form with a
separate command. Preserving the patched files through `ignorePaths`
so that `vendir sync` alone suffices. Rejected for the reason ADR 0010
gave: a preserved file silently stays at the old release. Keeping the
check script. Rejected: re-running the sync and requiring no difference
is the gate Kubernetes (`hack/verify-vendor.sh`), OpenShift, and Firefox
(`vendor-verify`) use. The lock file pins the reproduced commit, while a
small peeled-tag comparison in the workflow names a moved tag or an
unsynced `ref:` edit; neither requires a shell framework. The script's
remaining checks become release-bump review steps rather than a permanent
shell harness.
Keeping byte copies of the two headers. Rejected: a stale copy of the
kernel's C header would have Swift call functions as the old release
declared them, which the compiler cannot detect across a C boundary.

## Consequences

Anyone with vendir and git can sync from the two lines at the top of
`vendir.yml`; nothing else encodes ordering. The mechanism lands with the
implementation tasks of
[the vendir migration spec](../Specs/006-vendir-migration/plan.md); until the
recipe rewrite lands and the script is deleted, `Scripts/vendor-sync.sh`
remains the operational command. The header of `vendir.yml` is the standing
authority for which command is live. Verification adds the scoped
status comparison written in the `vendir.yml` header. Patch order is the
shell's glob order. That order does not matter while the patches touch
different files; the first dependent patch must add zero-padded numeric prefixes in
the style of `git format-patch`, so the glob order is the same in every
locale. Every patch file must end with a newline,
or concatenation can make an otherwise valid series fail with a misleading
patch-context error. A new Bitcoin Core release that changes code under a
patch stops `git apply` with the target file's name, not the patch file's
name. Patch files no longer apply to an upstream checkout as
written: `Development/Patches/UPSTREAMING.md` carries the `-p3` commands, and a
patched file that moves between the `bitcoind` and `libbitcoinkernel`
targets needs its patch path edited. The download folder is no longer a
git checkout, so anything needing the full upstream tree (the CMake
memo's build) clones the tag itself. The forwarding headers include a
file outside the public header folder, which holds while the package is
built from source and would not survive packaging the headers alone
into a binary framework. A hand-written file inside a vendored folder
must match an `ignorePaths` entry or the next sync deletes it; the CI
check reports that as a difference. A release bump carries extra review
duties: compare the old and new release tags in a partial upstream clone,
review upstream's kernel and crypto source lists and the nullability
annotations, and probe whether upstream now ships a file at a locally
preserved path.

## Correction, 2026-11-29

As first written this record called the LevelDB forwarding header one-line,
true of the design as then written. Implementation refined that design: the
committed header carries an include guard and an explanatory comment. The
plan and research documents were corrected then; this record was not, and
read as if the header were still a single line. The text above now drops the
count rather than restating a new one. The decision itself — hand-written
forwarding headers kept by `ignorePaths` — is unchanged.

## Correction, 2026-12-01

The T018–T020 implementation completes the tasks this record anticipated:
`Scripts/vendor-sync.sh` is deleted, and the patch artifacts live under
`Development/Patches/`. The transitional Consequences clause that kept the
script operational "until the recipe rewrite lands" is therefore historical,
and the `vendir.yml` header is the live command authority it already names.

Implementation review surfaced three operational caveats. First, the copy
step necessarily runs before the patch step, so a failed patch leaves freshly
copied pristine files in `Sources/`; the concatenated series is validated
before writing, so a patch-context failure writes no partial patch result,
and the recovery is to fix the patch and rerun the patch command or the whole
pair. Second, post-slice patches write only the destination paths they name;
copying a patched upstream file into another vendored slice requires a second
destination path or other explicit handling. Third, the `-p3` conversion is
correct for the current root-mapped daemon and kernel slices, while a future
library-slice patch needs slice-specific strip math. `vendir.yml` and
`Development/Patches/UPSTREAMING.md` carry the operational forms of these
caveats. The decision itself is unchanged.
