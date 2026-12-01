#!/usr/bin/env bash
# Inside the build container: the DC-1 kernel. Google's android12-5.10 GKI from the LTS branch (upstream 5.10.y
# merged, same KMI as the DC-1's stock kernel) + patches/, built with the branch's own build/build.sh and prebuilt
# clang. No KernelSU here: KernelSU is a loadable module, patched into the boot image afterwards (README).
# The DC-1's vendor modules stay stock; the KMI is frozen within android12-5.10, so they keep loading (kmi-check.sh).
#   kernel.sh sync      fetch/refresh the source only
#   kernel.sh build     (default) sync, reset, apply patches, build → /work/out/kernel-<UTC>/{Image,Image.gz,…}
#   kernel.sh package   only copy the last build's output
# DC1_KERNEL_PINS=<manifests/*.txt>: check out exactly those commits ("<path> <commit> <name>" per line) instead of
# the branch heads, e.g. to rebuild a release.
set -euo pipefail
K=/work/kernel-5.10 BRANCH=${DC1_KERNEL_BRANCH:-common-android12-5.10-lts} PATCHES=/src/patches
export HOME=/work/home LC_ALL=C
export GIT_AUTHOR_NAME="dc1 build" GIT_AUTHOR_EMAIL=nobody@localhost.invalid
export GIT_COMMITTER_NAME="dc1 build" GIT_COMMITTER_EMAIL=nobody@localhost.invalid
STEP=${1:-build}
mkdir -p "$K" "$HOME"
cd "$K"
DIST=out/android12-5.10/dist
if [ "$STEP" != package ]; then

echo ">> source: $BRANCH"
repo init -q -u https://android.googlesource.com/kernel/manifest -b "$BRANCH" --depth=1
repo sync -q -c -j4 --no-tags --force-sync
[ "$STEP" = sync ] && { echo ">> synced: $(git -C common log -1 --format='%h %cs %s')"; exit 0; }

echo ">> resetting to the manifest and applying $(ls "$PATCHES"/*.patch 2>/dev/null | wc -l) patch(es)"
repo forall -c 'git am --abort 2>/dev/null; git reset -q --hard; git clean -qfd' >/dev/null 2>&1
if [ -n "${DC1_KERNEL_PINS:-}" ]; then
  grep -v '^#' "$DC1_KERNEL_PINS" | while read -r path rev _; do
    git -C "$path" cat-file -e "$rev^{commit}" 2>/dev/null || git -C "$path" fetch -q --depth=1 "$(git -C "$path" remote | head -1)" "$rev"
    git -C "$path" checkout -q --detach "$rev"
  done
fi
for p in "$PATCHES"/*.patch; do
  [ -e "$p" ] || continue
  git -C common am -q "$p" || { echo "kernel.sh: $(basename "$p") does not apply to common/" >&2; exit 1; }
done

echo ">> building GKI aarch64 (common $(git -C common log -1 --format=%h), $(make -s -C common kernelversion 2>/dev/null))"
echo ">> source tree $(git -C common rev-parse 'HEAD^{tree}') (compare with the release's source manifest)"
rm -rf "$DIST"
BUILD_CONFIG=common/build.config.gki.aarch64 LTO=thin SKIP_MRPROPER=1 build/build.sh -j"${DC1_JOBS:-$(nproc)}"
fi
COMMON=$(git -C common log -1 --format=%h)

# This config dists Image and Image.lz4; the DC-1's stock boot.img carries a gzip kernel, so match that.
gzip -9 -n -c "$DIST"/Image >"$DIST"/Image.gz
DEST=/work/out/kernel-$(date -u +%Y%m%dT%H%MZ)
mkdir -p "$DEST"
cp "$DIST"/Image "$DIST"/Image.gz "$DIST"/System.map "$DEST"/
cp "$DIST"/vmlinux "$DEST"/ 2>/dev/null || true
( cd "$DEST" && sha256sum Image Image.gz >sha256sums.txt )
{
  echo "kernel $(strings "$DIST"/Image | grep -m1 '^Linux version [0-9]')"
  echo "branch=$BRANCH common=$COMMON tree=$(git -C common rev-parse 'HEAD^{tree}') patches=$(cd "$PATCHES" && ls *.patch 2>/dev/null | wc -l)"
} >"$DEST/build-info.txt"
echo ">> done: $DEST"; cat "$DEST/build-info.txt"
