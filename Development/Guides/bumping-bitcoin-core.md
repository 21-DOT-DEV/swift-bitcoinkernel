# Bumping Bitcoin Core

This guide is the ordered checklist for moving the pinned Bitcoin Core
release in `vendir.yml` to a newer release. A bump is a review procedure,
not only a `ref:` edit. Changing the pinned version needs the maintainer's
approval before work starts. Security advisories should be handled promptly.

The two-command sync is intentionally not repeated here. Use the commands in
the header of `vendir.yml`; that header names the commands that are correct
for the current branch.

## 1. Create the upstream review clone

Record the current release as `old_ref` and the intended release as
`new_ref`. The values below are examples that compare the previous release
with the currently pinned release. Change them for a real bump.

```sh
old_ref=v30.0
new_ref=v31.0
review=$(mktemp -d /tmp/bitcoin-review.XXXXXX) &&
  git init "$review" &&
  git -C "$review" remote add origin https://github.com/bitcoin/bitcoin.git &&
  git -C "$review" fetch --filter=blob:none --depth 1 origin \
    "refs/tags/${old_ref}:refs/tags/${old_ref}" \
    "refs/tags/${new_ref}:refs/tags/${new_ref}"
```

The filtered fetch downloads the tree structure first. Git fetches only the
file contents that later diff and probe commands read. The chain stops the
rest of the block if any command fails; resolve a failure there before
continuing, because the later blocks read the shell variables this one sets.

## 2. Review upstream build inputs

Compare the three build-setting templates, the two source lists, and the
public kernel header between the two tags.

```sh
git -C "$review" diff "${old_ref}^{}" "${new_ref}^{}" -- \
  cmake/bitcoin-build-config.h.in \
  src/crc32c/src/crc32c_config.h.in \
  src/leveldb/port/port_config.h.in \
  src/kernel/CMakeLists.txt \
  src/crypto/CMakeLists.txt \
  src/kernel/bitcoinkernel.h
```

The template diffs show whether the hand-written build-setting headers need
new entries. The CMake diffs show whether the duplicated kernel and crypto
source lists must change. The public-kernel-header diff is the input to
reviewing `Sources/libbitcoinkernel/include/libbitcoinkernel.apinotes` for
stale or missing nullability entries.

## 3. Probe for shadowed local files

`ignorePaths` keeps hand-written local files in place while vendir replaces
each destination. vendir copies a preserved local file over a colliding
upstream file without warning, so every entry is a literal path and every
distinct upstream path it can shadow is probed here. The probe list is
generated from `vendir.yml`, so this checklist follows the recipe rather than
duplicating it by hand. Generating it requires mikefarah `yq` version 4, a
command-line YAML reader. This guide was tested with yq 4.54.3.

The generated paths are upstream-relative. For the four library slices, the
generator prepends their upstream folder. For the two Bitcoin target slices,
the destination prefix is already upstream-relative. Both targets' top-level
module maps therefore probe the same upstream path once because the list is
sorted and deduplicated.

Run the probe against the intended release. No output is the passing result
for every probe. Any output means upstream now ships a file at or near a
locally preserved path; review whether to delete the local file, rename it,
or carry an explicit patch. Some probes are deliberately conservative — for
example, the current source filters would not copy a top-level upstream
`include/` file into either Bitcoin target — but any output still requires
review because the recipe may broaden before the file matters. The command
substitution enables `pipefail` locally so a failed generation cannot look
successful. The empty-list guard catches successful generation that returns no
paths, such as schema drift.

```bash
probe() {
  git -C "$review" ls-tree -r --name-only "${new_ref}^{}" -- "$1"
}
probe_paths=$(
  set -o pipefail
  yq -r '.directories[].contents[] | select(.ignorePaths) | .directory.path as $src | .ignorePaths[] | $src + "/" + .' vendir.yml |
    sed 's#^\.vendir-upstream/bitcoin/##' |
    sort -u
) &&
  if [ -n "$probe_paths" ]; then
    while IFS= read -r probe_path; do
      [ -z "$probe_path" ] || probe "$probe_path"
    done <<< "$probe_paths"
  else
    echo "probe generation returned no paths; treating the review as failed" >&2
    false
  fi
```

Run the same probe when adding or changing an `ignorePaths` entry, even
without a release bump. Entries stay literal rather than broadening into
patterns. In that case use the currently pinned tag as the probed release.

## 4. Update the pin and sync

After the review, edit the release tag in `vendir.yml` and run the two sync
commands documented in that file's header. Read the lock diff first: it
should show only the intended commit. A local patch that no longer fits
stops patch application and must be reworked or removed.

Update the release tag string in
`Sources/libbitcoinkernel/src/bitcoin-build-info.h` to the same release tag.

Update the version macros in both
`Sources/bitcoind/include/bitcoin-build-config.h` and
`Sources/libbitcoinkernel/src/bitcoin-build-config.h`:
`CLIENT_VERSION_MAJOR`, `CLIENT_VERSION_MINOR`, `CLIENT_VERSION_BUILD`, and
`CLIENT_VERSION_STRING`, plus `COPYRIGHT_YEAR` when upstream moved it. These
values feed `CLIENT_VERSION`, which becomes the user agent the node
announces to the network and the version the RPC reports; skipping them
ships a node announcing the old release. The template diff in step 2 cannot
catch this because the `.in` template holds placeholders, not values.

Update the release mentions outside the build as well: the pin references
in `Development/constitution.md` and the release link in `README.md`.

## 5. Recheck privacy manifests

Four manifests declare the required-reason calls made by the vendored
code: the package-product manifests `Sources/Bitcoin/PrivacyInfo.xcprivacy`
and `Sources/BitcoinKernel/PrivacyInfo.xcprivacy`, plus the demo-app
manifests `Projects/Resources/NodeApp/PrivacyInfo.xcprivacy` and
`Projects/Resources/KernelApp/PrivacyInfo.xcprivacy`. All four move together
because the vendored C++ links statically into each app executable; see
[`demo-apps.md` § "Privacy manifests"](demo-apps.md#privacy-manifests) for
the reasoning. Recheck the upstream calls after every sync because upstream
changes can invalidate those declarations.

```sh
grep -RInE '\b(stat|fstat|statfs)[[:space:]]*\(' \
  Sources/bitcoind Sources/libbitcoinkernel Sources/crc32c \
  Sources/leveldb Sources/minisketch Sources/secp256k1 || true
grep -RInE 'fs::(file_size|space|last_write_time)|KERN_BOOTTIME' \
  Sources/bitcoind Sources/libbitcoinkernel Sources/crc32c \
  Sources/leveldb Sources/minisketch Sources/secp256k1 || true
```

Compare the results with all four manifests. File timestamp, disk space,
and system boot time entries must match the calls the vendored code still
makes.

## 6. Re-evaluate local patches

Read every document under `Development/Patches/bitcoin/`. For each patch, decide whether
upstream fixed the problem, whether the patch still applies, and whether the
reason for carrying it locally remains true. Remove patches obsoleted by
upstream fixes. Prefer upstreaming fixes over carrying local divergence.

## 7. Validate the result

Build and test the package locally before opening the pull request, using
the package commands in [`ci.md` § “Validation commands”](ci.md#validation-commands).
The full Tier 1 CI matrix must run for every vendor re-sync or upstream bump.
Every bump is a security-relevant change under `Development/constitution.md`
§ Security-Relevant Changes, so use its security-review process and include
the `## Security implications` section described in
[`pull-request-descriptions.md`](pull-request-descriptions.md).
