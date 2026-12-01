#!/usr/bin/env bash
# Inside the build container: put a kernel.sh build's Image.gz into the DC-1's stock boot.img. Everything else stays
# stock: v4 header, os_version 12.0.0, os_patch_level (2023-11 on firmware 0.9.9.58; the TEE's rollback check reads the
# header SPL, not the kernel version, so moving between stock and ours never looks like a downgrade), the generic
# ramdisk, the 64 MiB partition size, and the build fingerprint prop. The GKI certification signature is dropped (it no
# longer matches the kernel) and the AVB hash footer is unsigned: the flash guide disables verification in vbmeta.
# Only for an unlocked tablet. Undo = `fastboot flash boot` with the stock boot.img.
#   repack.sh <kernel out dir> <stock boot.img>      → <dir>/boot-dc1-<kernelversion>.img + sha256
# The stock boot.img comes from Daylight's update for your firmware (unpacked with payload-dumper-go; see the ROM's
# flash guide, step 2).
set -euo pipefail
OUT=${1:?usage: repack.sh /work/out/kernel-<UTC> <stock boot.img>}
STOCK=${2:?usage: repack.sh /work/out/kernel-<UTC> <stock boot.img>}
T=/work/kernel-5.10/tools/mkbootimg
AVB=/work/kernel-5.10/prebuilts/kernel-build-tools/linux-x86/bin/avbtool
[ -f "$OUT/Image.gz" ] && [ -f "$STOCK" ] || { echo "repack.sh: need $OUT/Image.gz and $STOCK" >&2; exit 1; }
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

python3 "$T/unpack_bootimg.py" --boot_img "$STOCK" --out "$W/stock" >"$W/stock.txt"
grep -q '^boot image header version: 4$' "$W/stock.txt" || { echo "repack.sh: stock boot isn't header v4" >&2; exit 1; }
OSV=$(sed -n 's/^os version: //p' "$W/stock.txt") SPL=$(sed -n 's/^os patch level: //p' "$W/stock.txt")
SIZE=$(python3 "$AVB" info_image --image "$STOCK" | sed -n 's/^Image size: *\([0-9]*\) bytes$/\1/p')
FP=$(python3 "$AVB" info_image --image "$STOCK" | sed -n "s/^ *Prop: com.android.build.boot.fingerprint -> '\(.*\)'$/\1/p")
KVER=$(strings "$OUT/Image" | sed -n 's/^Linux version \([0-9][^ ]*\) .*/\1/p' | head -1)
[ -n "$OSV" ] && [ -n "$SPL" ] && [ -n "$SIZE" ] && [ -n "$KVER" ] || { echo "repack.sh: couldn't read stock header/footer or kernel version" >&2; exit 1; }

IMG="$OUT/boot-dc1-$KVER.img"
python3 "$T/mkbootimg.py" --header_version 4 --kernel "$OUT/Image.gz" --ramdisk "$W/stock/ramdisk" \
  --os_version "$OSV" --os_patch_level "$SPL" --output "$IMG"
python3 "$AVB" add_hash_footer --image "$IMG" --partition_name boot --partition_size "$SIZE" \
  ${FP:+--prop "com.android.build.boot.fingerprint:$FP"}

# Check: header fields still stock, kernel is ours, ramdisk byte-identical.
python3 "$T/unpack_bootimg.py" --boot_img "$IMG" --out "$W/new" >"$W/new.txt"
grep -q "^os patch level: $SPL$" "$W/new.txt" && grep -q "^os version: $OSV$" "$W/new.txt" \
  && cmp -s "$W/stock/ramdisk" "$W/new/ramdisk" && cmp -s "$OUT/Image.gz" "$W/new/kernel" \
  || { echo "repack.sh: verification of $IMG failed" >&2; exit 1; }
[ "$(stat -c %s "$IMG")" = "$SIZE" ] || { echo "repack.sh: size isn't $SIZE" >&2; exit 1; }
( cd "$OUT" && sha256sum "$(basename "$IMG")" >>sha256sums.txt )
echo "boot=$(basename "$IMG") header=v4 os=$OSV spl=$SPL size=$SIZE ramdisk=stock kernel=$KVER" >>"$OUT/build-info.txt"
echo ">> $IMG"; tail -1 "$OUT/build-info.txt"
