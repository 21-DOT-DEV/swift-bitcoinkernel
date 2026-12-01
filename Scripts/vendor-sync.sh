#!/usr/bin/env bash
# vendor-sync.sh — the source-sync recipe: vendir + patch re-apply.
#
# Replaces `swift package plugin subtree-sync` (the subtree CLI plus the
# committed Vendor/bitcoin mirror). Usage:
#
#   Scripts/vendor-sync.sh            # normal sync (bump `ref:` in vendir.yml first)
#   Scripts/vendor-sync.sh --locked   # reproduce the committed lock (CI gate)
#
# Three stages:
#
#   1. `vendir sync -d .vendir-upstream/bitcoin` — the lone `git:` entry
#      fetches bitcoin/bitcoin at the pinned ref into the gitignored
#      `.vendir-upstream/` filtered file tree. This is the only network
#      fetch. The tree is pristine only between stage 1 and stage 2 — after
#      a run it holds patched bytes and has no Git metadata, so validating
#      patches against pristine upstream (the role `patches/UPSTREAMING.md`
#      documents) requires a separate upstream clone or re-running stage 1
#      (`vendir sync -d .vendir-upstream/bitcoin`).
#
#   2. `git apply --directory=.vendir-upstream/bitcoin patches/bitcoin/*.patch`
#      — re-apply the five maintained patches to the pristine filtered
#      download before anything slices it. One `--check` across the whole
#      set runs first, so a patch that no longer applies aborts before ANY
#      write — that failure IS the drift tripwire (the constitution's
#      "reapply after every extraction" requirement).
#
#   3. `vendir sync -d <each slice>` — `directory:` slices copy the
#      PATCHED cache into Sources/ and Tests/ (local copies, no refetch).
#      The fixture slices land directly in the semantic subfolders the
#      test bundle reads, so no post-copy fixup remains.
#
# bash 3.2-safe (macOS ships bash 3.2).

set -euo pipefail
cd "$(dirname "$0")/.."

# Only --locked is accepted. Directory selection is fixed below on purpose:
# a bare `vendir sync` in stage 3 would re-select the git: download too,
# wiping the just-applied patches before the slices copy — and arbitrary
# `-d` passthrough would reorder that same class of bug.
LOCKED_FLAG=""
if [[ "${1:-}" == "--locked" ]]; then
    LOCKED_FLAG="--locked"
    shift
fi
if [[ $# -ne 0 ]]; then
    echo "usage: $0 [--locked]" >&2
    exit 2
fi

echo "==> vendir sync (filtered upstream download)"
vendir sync $LOCKED_FLAG -d .vendir-upstream/bitcoin

echo "==> git apply patches/bitcoin/*.patch"
# One --check across ALL patches, then one apply: a per-patch loop that
# checked and applied in turn would leave patches 1..N-1 written when
# patch N's check fails — a partial write. Checking the whole set first
# keeps a failed patch from mutating the pristine tree at all.
git apply --check --directory=.vendir-upstream/bitcoin patches/bitcoin/*.patch
for patch in patches/bitcoin/*.patch; do
    echo "    $patch"
done
git apply --directory=.vendir-upstream/bitcoin patches/bitcoin/*.patch

echo "==> vendir sync (directory slices)"
# `-d` on every directory: destination — never the bare sync. A bare
# `vendir sync` re-syncs `.vendir-upstream/bitcoin` as well, replacing the
# patched file tree with a pristine filtered download so UNPATCHED bytes
# land in Sources/ (observed: logging.cpp, rpc/server.h, compat.h regressed).
# Each selected contents destination still gets its own full wipe+replace;
# for the fixture slices those destinations are the rpc/ and blockfilters/
# subfolders, not their shared Fixtures/ parent.
vendir sync $LOCKED_FLAG \
    -d Sources/crc32c \
    -d Sources/leveldb \
    -d Sources/minisketch \
    -d Sources/secp256k1 \
    -d Sources/libbitcoinkernel \
    -d Sources/bitcoind \
    -d Tests/BitcoinTests/Fixtures/rpc \
    -d Tests/BitcoinTests/Fixtures/blockfilters

echo "==> vendor-sync done"
