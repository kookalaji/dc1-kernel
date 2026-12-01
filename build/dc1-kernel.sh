#!/usr/bin/env bash
# Host side: build the container image and run one step in it. Linux x86_64, Podman or Docker. ~20 GB of disk.
#   build/dc1-kernel.sh sync                              fetch the kernel source into $DC1_WORK/kernel-5.10
#   build/dc1-kernel.sh build                             apply patches/ and build → $DC1_WORK/out/kernel-<UTC>/
#   build/dc1-kernel.sh repack <out dir> <stock boot.img>   boot image with our kernel, stock header/SPL/ramdisk
#   build/dc1-kernel.sh kmi <stock modules dir>           check the stock vendor modules against the last build
# DC1_WORK defaults to ./work; DC1_KERNEL_PINS=/src/manifests/<release>.txt builds a release's exact source.
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mkdir -p "${DC1_WORK:-$HERE/work}" && cd "${DC1_WORK:-$HERE/work}" && pwd)
ENGINE=${DC1_ENGINE:-$(command -v podman || command -v docker)}
IMAGE=localhost/dc1-build
STEP=${1:?usage: dc1-kernel.sh sync | build | repack <out dir> <stock boot.img> | kmi <stock modules dir>}
shift
"$ENGINE" build -q -t "$IMAGE" "$HERE/build" >/dev/null
U=(); [ "$(basename "$ENGINE")" = podman ] && U=(--userns=keep-id --security-opt label=disable) || U=(--user "$(id -u):$(id -g)")
RUN=("$ENGINE" run --rm "${U[@]}" -e DC1_JOBS="${DC1_JOBS:-$(nproc)}" -v "$WORK:/work" -v "$HERE:/src:ro")
[ -n "${DC1_KERNEL_PINS:-}" ] && RUN+=(-e DC1_KERNEL_PINS="$DC1_KERNEL_PINS")
case $STEP in
  sync|build) exec "${RUN[@]}" "$IMAGE" bash /src/build/kernel.sh "$STEP" ;;
  repack)
    OUT=$(cd "${1:?out dir}" && pwd) STOCK=$(cd "$(dirname "${2:?stock boot.img}")" && pwd)/$(basename "$2")
    exec "${RUN[@]}" -v "$OUT:/kout" -v "$STOCK:/stock-boot.img:ro" "$IMAGE" bash /src/build/repack.sh /kout /stock-boot.img ;;
  kmi)
    MODS=$(cd "${1:?stock modules dir}" && pwd)
    exec "${RUN[@]}" -v "$MODS:/mods:ro" "$IMAGE" bash /src/build/kmi-check.sh /mods ;;
  *) echo "unknown step $STEP" >&2; exit 2 ;;
esac
