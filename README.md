# DC-1 kernel

The kernel for [kookalaji Android 17 for the Daylight DC-1](https://github.com/kookalaji/dc1-android17): Google's
Android 12 / 5.10 generic kernel (GKI, `android12-5.10-lts`) plus security fixes that haven't reached that branch yet,
repacked into the DC-1's stock boot image. Daylight's own drivers are vendor modules that stay stock; the GKI kernel
interface (KMI) is frozen within `android12-5.10`, so they keep loading. The DC-1 ships with 5.10.198 from January
2024.

This repository is the corresponding source for the kernel in every release's boot images (GPL-2.0): the exact
upstream revisions in `manifests/`, our patches in `patches/`, and the scripts that build and repack it.

## v1: `boot-dc1-5.10.275-android12-9-gd83803e7b620.img`

| | |
|---|---|
| Base | `https://android.googlesource.com/kernel/common`, branch `android12-5.10-lts`, commit `3c6d522107842af344ed0e36a82774a709129955` ("Merge 5.10.275 into android12-5.10-lts", 2026-11-23) |
| Patches | all 44 files in `patches/` (0001, 0006–0014, 0019–0052), applied in order with `git am` |
| Result | source tree `91f29c860f802bf74dee763560f31c9b5062389d` (`git rev-parse HEAD^{tree}` after the patches; the build commit was `d83803e7b620`, hence the version suffix) |
| Build | `BUILD_CONFIG=common/build.config.gki.aarch64 LTO=thin build/build.sh`, Google's prebuilt clang 12.0.5; other projects pinned in `manifests/v1-5.10.275-android12-9-gd83803e7b620.txt` |
| Boot image | v4 header, stock os_version 12.0.0 and patch level 2023-11, stock generic ramdisk, 64 MiB, unsigned AVB hash footer |
| KMI check | 302 stock vendor modules, 14077 symbol imports, 0 CRC mismatches, 0 unresolved, `module_layout` matches |

`uname -r` says 5.10.275 because the fixes from 5.10.276 are picked individually, not merged.

The patches:

- **0001** usbnet: drop RX completions longer than the buffer instead of panicking (ours: the DC-1's USB host
  controller can report an impossible length on suspend, which panicked the kernel with a USB Ethernet adapter).
- **0006, 0007** BPF backports to 5.10: link-info use-after-free (CVE-2026-90392), `pcpu_init_value` out-of-bounds
  read (CVE-2026-53076).
- **0008** af_unix: read `tail->len` under the receive queue lock (ours, CVE-2026-64109; upstream's fix isn't suitable
  before 6.5).
- **0009–0014, 0019–0051** 39 security fixes from upstream 5.10.276 that Android's branch hasn't merged yet: Bluetooth,
  IPv4/IPv6 routing, netfilter, BPF, xfrm, calipso, igmp, tun, cdc_ncm, TCP Fast Open, KEYS, aio, input, GPT, ext4,
  crypto, dm-crypt/dm-sysfs, USB gadget, module loading, bootconfig, page_alloc, runtime PM, statx. Each keeps its
  upstream author and message.
- **0052** NoisyTCP (CVE-2026-99288), arm64 part: our 5.10 backport of upstream `5b5d8f351dd9` (acquire/release
  refcount ordering for lockless socket lookups). Adds `refcount_inc_not_zero_acquire()` and `refcount_set_release()`
  as static inlines, so the KMI is unchanged. With it, NoisyTCP is fully fixed.

Not included from 5.10.276: four vhost IOTLB fixes (they depend on a struct change that would break the KMI; vhost
isn't reachable by Android apps) and four fixes that don't apply to this branch (nft_ct expectations, negative dst
advice, `sock_confirm_neigh()`, f_midi).

## Root (KernelSU)

The release's `boot-ksu.img` is this boot image patched with KernelSU **v3.3.1**'s loadable module for
`android12-5.10`, using KernelSU's own tool:

```
ksud boot-patch -b boot-dc1-5.10.275-android12-9-gd83803e7b620.img --kmi android12-5.10
```

KernelSU is GPL (kernel module GPL-2.0, the rest GPL-3.0): https://github.com/tiann/KernelSU, tag `v3.3.1`. The release
attaches its source tarball. `boot-plain.img` is the unpatched image.

## Building

On a Linux x86_64 host with Podman or Docker (~20 GB of disk):

```
DC1_KERNEL_PINS=/src/manifests/v1-5.10.275-android12-9-gd83803e7b620.txt build/dc1-kernel.sh build
build/dc1-kernel.sh repack work/out/kernel-<UTC> /path/to/stock/boot.img
build/dc1-kernel.sh kmi /path/to/stock-modules        # see build/kmi-check.sh for the layout
```

The build prints the source tree hash; it must equal the one above. The kernel binary itself won't be bit-identical
(the build embeds a timestamp and the commit ID, which depends on when the patches were applied), but the source is.

The stock `boot.img`, `vendor_boot.img` and `vendor_dlkm.img` come from Daylight's update for your firmware; the ROM's
[flash guide](https://github.com/kookalaji/dc1-android17/blob/main/docs/FLASH.md) (step 2) shows where to get it.

## Support window

Upstream Linux 5.10 reached end of life in December 2026. Google maintains `android12-5.10` until July 2027. After
that, every fix is a backport carried here. Moving to a newer kernel needs Daylight's vendor modules rebuilt, which
needs MediaTek source that isn't public.

## License

GPL-2.0 (LICENSE), like the kernel. Patches taken from upstream keep their authors and Signed-off-by lines.
