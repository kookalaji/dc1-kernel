#!/usr/bin/env bash
# Inside the build container: will the DC-1's stock vendor modules load on our kernel? Checks every module's
# modversions (__versions: CRC per imported symbol) against the last kernel.sh build's Module.symvers. Any CRC
# mismatch or unresolved import = a driver that won't load. v1 (5.10.275-android12-9-gd83803e7b620): 302 modules,
# 14077 imports, 0 CRC mismatches, 0 unresolved, module_layout matches.
#   kmi-check.sh <stock modules dir>
# The modules dir holds the stock .ko files from two images of Daylight's update for your firmware:
#   dlkm/  vendor_dlkm.img's /lib/modules (e.g. `debugfs -R "rdump /lib/modules dlkm" vendor_dlkm.img`)
#   vb/x/  vendor_boot.img's ramdisk modules (mkbootimg's unpack_bootimg.py → lz4 -d vendor_ramdisk00 → cpio -idm)
set -euo pipefail
M=${1:?usage: kmi-check.sh <stock modules dir>} K=/work/kernel-5.10
BT=$K/prebuilts/kernel-build-tools/linux-x86/bin
CL=$K/prebuilts-master/clang/host/linux-x86/llvm-binutils-stable
export PATH=$BT:$CL:$PATH
cd $M
echo "vendor_boot modules: $(find vb/x -name '*.ko' | wc -l)"
python3 - "$K/out/android12-5.10/common/Module.symvers" $(find dlkm vb/x -name '*.ko' | sort) <<'PY'
import sys, struct, subprocess, collections
symvers = {}
for line in open(sys.argv[1]):
    crc, sym, mod, *_ = line.split('\t')
    symvers[sym] = int(crc, 16)
mods = sys.argv[2:]
exports = {}      # symbols exported by vendor modules themselves
imports = {}
for m in mods:
    out = subprocess.run(['llvm-objcopy', '-O', 'binary', '--only-section=__versions', m, '/dev/stdout'],
                         capture_output=True).stdout
    imp = {}
    for i in range(0, len(out) - 63, 64):
        crc, name = struct.unpack('<Q56s', out[i:i+64])
        imp[name.split(b'\0')[0].decode()] = crc & 0xffffffff
    imports[m] = imp
    nm = subprocess.run(['llvm-nm', '--defined-only', m], capture_output=True, text=True).stdout
    for l in nm.splitlines():
        p = l.split()
        if len(p) == 3 and p[2].startswith('__ksymtab_'):
            exports[p[2][len('__ksymtab_'):]] = m
bad = collections.defaultdict(list); missing = collections.defaultdict(list); ok = 0
for m, imp in imports.items():
    for s, c in imp.items():
        if s in symvers:
            if symvers[s] != c: bad[m].append(s)
            else: ok += 1
        elif s not in exports and s != 'module_layout':
            missing[m].append(s)
print(f"modules: {len(mods)}  kernel symbol imports matching CRC: {ok}")
print(f"CRC mismatches: {sum(len(v) for v in bad.values())} in {len(bad)} modules")
for m, v in sorted(bad.items()): print('  MISMATCH', m.split('/')[-1], v[:6])
print(f"imports found in neither our kernel nor any vendor module: {sum(len(v) for v in missing.values())} in {len(missing)} modules")
for m, v in sorted(missing.items()): print('  MISSING', m.split('/')[-1], v[:6])
lay = [imp.get('module_layout') for imp in imports.values() if 'module_layout' in imp]
print('module_layout CRCs in vendor modules:', sorted(set(hex(x) for x in lay)), ' ours:', hex(symvers.get('module_layout', 0)))
PY
