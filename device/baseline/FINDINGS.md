# Phase 0 baseline findings (2026-12-04, wireless ADB, no root)

- Build: `qti/kalama/kalama:13/TKQ1.231222.001/eng.Thor.20260206.163241:user/release-keys`, build type `user`, first API level 33, slot `_a`, bootloader unlocked (orange).
- Kernel: `5.15.123-android13-8-gafd857749d1f`, built 2026-02-05 by "build-user@build-host", AOSP Clang 14.0.7 (r450784e).
- Module vermagic: `5.15.123-gafd857749d1f SMP preempt mod_unload modversions aarch64`.
- Root: `adb root` impossible (user build). Root via **Magisk 31.1** (`/product/bin/su -> magisk`, patched into `init_boot_a`); shell granted 2026-12-04.
- Partitions: boot, init_boot, vendor_boot, dtbo, vbmeta, vbmeta_system, recovery (all A/B), super.
- `system_dlkm` EXISTS, but contains only `zram.ko` and `zsmalloc.ko`.
- `vendor_dlkm`: 292 `.ko`; vendor_boot ramdisk: 306 `.ko` (102 in first-stage `modules.load`). All 387 loaded modules are covered by pulled `.ko` files.
- `module_crcs.txt`: 34,101 (symbol, CRC, module, source) entries from vendor_dlkm + system_dlkm + vendor_boot, 4,386 unique symbols (includes inter-module symbols; CI must filter to vmlinux exports). No symbol has conflicting CRCs.
- RAM: MemTotal 7.36 GB. Swap: zram0 4 GiB (lzo-rle, prio 32758) + `/data/swap.img` 4 GiB file swap (prio 0).
- VM: swappiness 100, max_map_count 65530, MGLRU 0x0000, THP `[never]`.
- I/O: sda-sdf `bfq`, read_ahead 512. Net: cubic (only reno/cubic), qdisc pfifo_fast.
- CPU: policy0 (0-2) 2.016 GHz, policy3 (3-6) 2.803 GHz, policy7 (7) 3.187 GHz, all `walt`.
- GPU: max 680 MHz, governor msm-adreno-tz. `/dev/ntsync` missing.
- Slots: `boot_a == boot_b`; `init_boot_a != init_boot_b` (Magisk on a); `vendor_boot_a != vendor_boot_b` (slot b likely older build). Active slot: a.
- vendor_boot: header v4, cmdline `video=vfb:640x400,bpp=32,memsize=3072000 nosoftlockup bootconfig buildvariant=user`, bootconfig `androidboot.hardware=qcom androidboot.memcg=1 androidboot.usbcontroller=a600000.dwc3`.
- Backups: 14 images (boot, init_boot, vendor_boot, dtbo, vbmeta, vbmeta_system, recovery; both slots) in `device/backup/`, sha256 verified against the device (`SHA256SUMS`). Local only, never committed.
- Privacy: getprop/cmdline/bootconfig/dmesg stay local (gitignored), they may contain serial numbers or MACs.

## KMI analysis vs. Google GKI (2026-12-04)
Tool: `scripts/check_module_crcs.py` (imports of all stock modules vs. kernel `vmlinux.symvers`).
- Google GKI builds 5.15.123 (ab11185979), 5.15.137 (ab11194610, ab11768710, ab12401338) and
  5.15.211 (android13-5.15-2026-09_r6, ab16965219) ALL give the identical result:
  2,814 matched, 1,526 provided by modules, **44 CRC mismatches**, 2 unresolved.
  -> Google's KMI is stable across LTS updates; the AYN stock kernel deviates from GKI.
- Mismatch group A (real ABI change): `struct mmc_host` has an extra field
  `u32 cd_debounce_delay_ms;` between `max_current_180` and `caps` (BTF of stock kernel).
  Affects all `mmc_*`/`sdhci_*` exports -> `sdhci-msm` (SD card!) would not load.
- Mismatch group B (CRC only): 11 exports of `drivers/base/power/wakeup.c`
  (`__pm_relax`, `__pm_stay_awake`, `pm_relax`, `pm_stay_awake`, `pm_wakeup_*_event`,
  `device_init_wakeup`, `device_set_wakeup_capable`, `device_wakeup_disable`,
  `wakeup_source_register/unregister`). BTF shows `struct wakeup_source` and all other
  types identical -> genksyms input differs (e.g. changed includes), ABI unchanged.
  Used by gunyah, dwc3-msm (USB), cnss2 / qca_cld3 (Wi-Fi), qti_battery_charger,
  msm_geni_serial, pci-msm … -> a plain Google GKI would very likely not boot properly.
- Unresolved: `glink_touch_channel_init`, `glink_touch_tx_msg` (used by `pt_ts`, `raydium_ts`,
  which are not loaded on the Thor) -> irrelevant.
- Full BTF diff stock vs. Google 5.15.123: besides `mmc_host` only
  `enum sel_inos` (+`SEL_ENFORCE_START`, selinuxfs, internal) and extra built-in drivers:
  Realtek r8168 Ethernet, `i2c-dev` (`/dev/i2c-2..7` in use), 6LoWPAN, a `switch_dev` class.
- Stock BTF saved as `stock_vmlinux.btf` (local only, gitignored).
- LineageOS `android_kernel_ayn_qcs8550` (5.15.223) does NOT carry the `mmc_host` change
  (it rebuilds all modules) -> not usable as source for stock-module compatibility.

## Reproducing the AYN KMI deviations (CI, 2026-12-04)
- Run 47289168985 (ACK android13-5.15 @ bd343994e82a, Clang r450784e, compat `mmc`):
  CRC gate failed on exactly the 11 wakeup symbols -> `struct mmc_host` fix confirmed
  (all 33 mmc/sdhci CRCs match stock).
- `scripts/find_wakeup_crc.py` (~2000 variants): adding a GPIO header to
  `drivers/base/power/wakeup.c` reproduces all 11 stock CRCs. Every full match
  (`linux/gpio.h`, `linux/of_gpio.h`, `linux/gpio/driver.h`, …) pulls in
  `struct gpio_chip`; AYN most likely added `#include <linux/gpio.h>`.
- Build resources: `ld.lld` peaks at ~14.7 GB RSS during the vmlinux ThinLTO link.
- **Run 47305009666 (compat `full`: mmc_host field + `#include <linux/gpio.h>` in wakeup.c):
  device CRC gate PASS – 0 mismatches, 0 unresolved** (2,858 matched in vmlinux, 1,526 provided
  by modules, 2 ignored). Kernel `5.15.223-android13-8-g6787a3f2a990`, build time 20 min.
- Link memory with the systemd scope: swap peaked at 16.4 GB, runner kept >= 1.3 GB RAM free.
- Run 47309517449 (ThinLTO like stock, I2C_CHARDEV=y, LOG_BUF_SHIFT=22): config gate PASS
  (4 allowlisted deviations from gki_defconfig), CRC gate PASS, boot.img (header v4, unsigned AVB
  footer) built; cold build 17 min, no swap used.
- RAM boot test of run 47309517449 (`fastboot boot`): Android boots, 386/387 modules load, GPU,
  audio, both displays, touch, SD card, charging and USB work. **Wi-Fi fails**: `cnss_pci ... BAR 0:
  can't assign (bogus alignment)`, `kiwi_v2` not loaded. Cause: the 5.15 LTS backport
  "of: address: Add support for 3 address cell bus" (absent in v5.15.170, present in v5.15.180)
  adds a `default-flags` bus matching every node with `#address-cells = 3`. The Thor PCIe node
  `qcom,pcie@1c00000` has no `device_type` and is not named `pcie`, so its `ranges` are parsed
  with raw flag cells (`root bus resource [??? ... flags 0x2000000]`) and the endpoint gets no
  MEM window. Fix: `apply_compat.sh full` disables that bus match (stock 5.15.123 behaviour).
- `/system/etc/bpf/fuse_media.o` is rejected by the verifier (`Permission denied`) on stock and
  on our kernel alike - not a regression.
- RAM boot test of run 47316580311 (with the of/address fix): 387/387 stock modules load, no
  version/CFI/format errors; PCIe root bus gets `mem 0x60200000-0x63ffffff` as on stock, Wi-Fi
  (kiwi_v2) connects (ping OK), Bluetooth on/off, GPU, audio card, 2 displays, touch, SD card,
  charging and /dev/i2c-* work. Fan and controls need a hands-on check by the user.

## Phase 3: toolchain (2026-12-04)
ACK `bd343994e82a`, compat full, same fragment. All candidates pass config and CRC gates
(0 mismatches); only warning is a host-tool one (`scripts/sorttable.c`, -Wunused-but-set-global).

| Clang | AOSP rev | Run | Gates | RAM boot |
|---|---|---|---|---|
| 24.0.1 | r639965 | 47319650440 | PASS | PASS: 387/387 modules, Wi-Fi, 0 CFI/Oops/BUG after ~8 min user load test |
| 23.0.1 | r614150 | 47319660094 | PASS | not tested (fallback) |
| 22.0.2 | r596125 | 47319669775 | PASS | - |
| 22.0.0 | r584948 | 47319678917 | PASS | - |
| 20.0.0 | r547379 | 47319687972 | PASS | - |
| 14.0.7 | r450784e | 47316580311 | PASS | PASS (stock toolchain) |

Decision: default Clang 24.0.1 (r639965), fallback 23.0.1 (r614150).

## Phase 4.1: KernelSU-Next (2026-12-04)
- KernelSU-Next v3.4.2 (`4c706b5938665866ebe16944a481a7b91e3396af`) built in via
  `scripts/add_kernelsu.sh`; KSU_VERSION 33355 = official manager build. Run 47325969060 (Clang
  24.0.1): config gate PASS (CONFIG_KSU only new deviation), CRC gate PASS (0 mismatches, checked
  locally; the CI boot.img step had hit an HTTP 503 from googlesource).
- Magisk removed with user approval: stock `init_boot` restored to `init_boot_a` from
  `device/backup/init_boot_b.img` (verified stock: Magisk's `.backup/.magisk` records
  `SHA1=f5d53e58...` = sha1 of init_boot_b.img; original init identical). Magisk leftovers and the
  old disabled module `ayn-thor-tuner` backed up to `device/backup/magisk_leftovers_20261204/`,
  then removed; Magisk app uninstalled.
- RAM boot: manager reports Working / 33355 / GKI, `su` from adb shell gives `u:r:ksu:s0`,
  387/387 modules, 0 CFI/Oops/BUG, Wi-Fi, GPU, audio, 2 displays, SD, charging OK.
- SELinux is permissive on the AYN stock firmware too (all AVC lines `permissive=1` in the stock
  dmesg) - not caused by our kernel.
- Until our kernel is flashed to `boot`, a normal reboot gives stock kernel without root.

## Phase 4.2: NTSync (2026-12-04)
- WildKernels/kernel_patches@70c394f16d82 `ntsync_base.patch` + `ntsync_compat_android13-5.15.patch`,
  vendored in `patches/ntsync/` (sha256 pinned). Run 47329075010 (Clang 24.0.1, KSU + NTSync):
  config gate PASS (CONFIG_NTSYNC new), CRC gate PASS (0 mismatches).
- RAM boot: `/dev/ntsync` crw-rw-rw- `u:object_r:gpu_device:s0`, 387/387 modules, 0 CFI/Oops/BUG.
- Winlator (com.winlator.vanilla) with Proton 11.0-7 arm64ec, Skyrim: with the container default
  `WINEESYNC=1` wineserver opens /dev/ntsync but uses esync (0 ntsync objects, ~1500 eventfds).
  After removing WINEESYNC from the container env: 1095 `anon_inode:ntsync` objects (wineserver
  870, game 124), 0 esync memfds, no kernel errors. Proton opt-out variable: `PROTON_NO_NTSYNC`.

## Phase 4.3: MGLRU (2026-12-04)
- Stock and gki_defconfig: `CONFIG_LRU_GEN=y` but disabled (`/sys/kernel/mm/lru_gen/enabled`
  0x0000). Android init.rc only reacts to `persist.device_config.mglru_native.lru_gen_config`
  (unset on the Thor). `CONFIG_LRU_GEN_ENABLED=y` flips the static key default only.
- Run 47333245475 (Clang 24, KSU, NTSync, MGLRU): config + CRC gate PASS (0 mismatches).
  RAM boot: lru_gen 0x0003 = maximum on arm64 (NONLEAF_YOUNG is only reported with
  CONFIG_ARCH_HAS_NONLEAF_PMD_YOUNG, x86 only; mm/vmscan.c), 387/387 modules, 0 errors.
- User load test (Winlator game + apps on the 2nd screen), 2 min after boot: zram 593 MB -> 144 MB
  (ratio ~4.1), pswpout 374k pages, allocstall 30, PSI memory some avg60 0.26 %, full 0.15 %;
  lmkd killed only cached apps (oom_score_adj >= 900), no kernel errors.
- Swap layout: zram0 4 GiB (prio 32758) plus AYN's `/data/swap.img` 4 GiB file swap (prio 0,
  unused while zram has room). Relevant for Phase 4.4 (ZRAM).

## Phase 4.4: ZRAM (2026-12-04) - no kernel change
- zram/zsmalloc are stock GKI modules from `system_dlkm` (not in our boot image); zram0 4 GiB,
  `lzo-rle` (CONFIG_ZRAM_DEF_COMP, stock and gki_defconfig), max_comp_streams 8, swappiness 100,
  page-cluster 0, bg cgroup swappiness 140. lz4, zstd, deflate are already available in-kernel.
- No vetted LZ4/zram patch at WildKernels/kernel_patches@70c394f1; no stock module uses LZ4_*
  symbols directly.
- Benchmark on the device (temporary zram1, 516 MiB of real anonymous memory from the biggest
  processes, 323 MiB of it zero/same-filled, 193 MiB real data; 3 runs each, MGLRU kernel):

  | Algorithm | Ratio | Write (516 MiB) | Read (516 MiB) |
  |---|---|---|---|
  | lzo-rle | 2.7 | 993-1086 ms | 295-320 ms |
  | lz4 | 2.5 | 1021-1318 ms | 273-298 ms |
  | zstd | 3.8 | ~1900 ms | 525-534 ms |

  lz4 vs lzo-rle: within noise (read ~5 % faster, 7 % worse ratio). zstd: ~40 % more data per
  RAM, but ~1.8x slower swap-in. Decision: no kernel change; algorithm/size are runtime settings
  and go to the tuner (Phase 5) with an A/B test (lzo-rle vs zstd) under real use.

## Phase 4.5: ptrace fix and usbhid.jspoll (2026-12-04) - no kernel change
- `gki_ptrace.patch` (WildKernels/kernel_patches@70c394f1, sha256 1c56885c...) backports the
  mainline change that moves setting `ptrace_message` into `ptrace_stop()` (new
  `ptrace_notify(int, unsigned long)` signature; not exported in 5.15, so KMI-neutral) and adds
  extra resets of `ptrace_message` to avoid leaking stale data such as the zygote PID - a root
  detection hiding measure. Nothing in it targets Wine/FEX; the plan's assumption was not
  verified. Not applied.
- `usbhid.jspoll`: usbhid is built in (`CONFIG_USB_HID=y`), `/sys/module/usbhid/parameters/jspoll`
  is writable at runtime (default 0 = device bInterval). The built-in Thor gamepad ("Xbox Wireless
  Controller", 2020:0112) is a virtual uinput device (`/sys/devices/virtual/input/input9`)
  created by AYN userspace, so jspoll does not affect it; only external wired USB controllers.
  Optional runtime setting for the tuner (Phase 5).

## Phase 4.6: Baseband-guard (2026-12-04)
- vc-teahouse/Baseband-guard@48d9fdea643bcb41d204541400e9d8656b97a54f (GPL-2.0, main; last
  release v1.1 is from 2025-12) via `scripts/add_bbg.sh`; `CONFIG_LSM` with `baseband_guard`
  right after `selinux`. Run 47338018012: config gate PASS (CONFIG_BBG, CONFIG_LSM), CRC gate PASS.
- Logic: processes in the SELinux domains su/ksu/magisk (and their children) are untrusted; for
  them writes, setattr and destructive ioctls on block devices are denied unless the partition is
  boot/init_boot/vendor_boot/vendor_kernel_boot/dtbo/vbmeta*/recovery/userdata/cache/metadata/misc
  or zram. Other domains (init, update_engine, vold ...) are not affected.
- RAM boot: banner "baseband_guard version: 48d9fdea", 387/387 modules, 0 CFI/Oops/BUG, MGLRU,
  NTSync and KernelSU unchanged. Test as `u:r:ksu:s0` with `touch -c` on the device nodes (only
  the /dev inode timestamp, never partition data): modem_a, xbl_a, persist denied (dmesg
  `deny setattr on protected partition`, modem_a mtime unchanged), misc and boot_a allowed
  (mtime updated). Note: toybox touch exits 0 even when utimensat fails.

## Phase 5: tuner measurements (2026-12-04, kernel run 47338018012, RAM boot)
- Wi-Fi `cmd wifi force-low-latency-mode`: ping to the router, 200 x 50 ms, 2 runs each:
  disabled avg 4.96/4.72 ms (mdev 3.7/1.9), enabled 4.49/4.56 ms (mdev 2.9/3.3) - no
  measurable gain; streaming apps request the low-latency lock themselves. Not in the tuner.
- I/O scheduler, cold-cache read of 380 MiB Winlator imagefs files on UFS (2 runs):
  bfq 748/751 ms, mq-deadline 726/725 ms, none 729/719 ms; parallel with a second reader
  730-764 ms for all. <= 3 %, stock bfq kept. (SD card numbers invalid: FUSE path served from
  cache despite drop_caches.)
- THP: stock `never`. With `madvise`, Skyrim (Winlator, Proton 11 arm64ec/FEX) gets 8-38 MB
  AnonHugePages. Metric: CPU time of TESV.exe over 31 s at a constant 60 fps (vsync), same save
  and position, game restarted per setting: madvise 64.8 / 68.5 s, never 65.8 / 64.8 s -
  no measurable gain. Not in the tuner. (SurfaceFlinger `--latency` works on the
  `SurfaceView[...XServerDisplayActivity](BLAST)#N` layer; the id changes when the activity is
  recreated.)
- vm.max_map_count: Skyrim uses 4545 of 65530 maps; raised to 1048576 as crash prevention for
  bigger Wine/Proton titles (same as current Fedora/Ubuntu/Arch/SteamOS defaults), no cost.
- Tuner v0.1.0 (`companion/thor-tuner`, `scripts/build_tuner.sh`): max_map_count, optional zram
  algorithm via /data/adb/thor-tuner.conf (default lzo-rle = unchanged).
- Tuner v0.1.0 boot test: max_map_count OK, but zram stayed OFF after the switch. KernelSU runs
  service.sh in busybox ash standalone mode; busybox `swapon` has no `-p`. v0.1.1 calls
  `/system/bin/toybox` for swapoff/mkswap/swapon; verified under `ASH_STANDALONE=1 busybox sh`
  (zstd -> lzo-rle, swap active, prio 32758).

## Phase 6: measurement (2026-12-04) - stopped by user decision, no stock comparison
- `scripts/bench_thor.sh` (no root): boot time, 14 apps cold start + relaunch (HOT/WARM = kept),
  lmkd/am kills, swap/refault counters, optional incompressible dd memory hog (oom_score_adj -1000).
- Custom kernel aaec314 only: boot to enable_screen 10.7 s; no hog: 22/28 kept, avg cold start
  252 ms; 2 GB hog: 10/28 kept (round 1: 1/14 with 20 lmkd kills, round 2: 9/14), avg cold start
  261 ms; 3 GB hog: 0/14 kept. The urandom hog fills zram with incompressible data, so lmkd
  swap-low policy likely dominates - not a clean MGLRU/zram comparison (unverified).
- Stock comparison not run (user: go on with Phase 7).

## Comparison with the LineageOS AYN 5.15 tree (2026-12-05)
Source: LineageOS/android_kernel_ayn_qcs8550 (branch lineage-24.0, 5.15.223, head 5646ff2f4a18) and
LineageOS/android_kernel_ayn_qcs8550-devicetrees (lineage-24.0). LineageOS builds all vendor modules
itself, so it does not need the stock KMI; it is not a copy of the AYN stock kernel.
- `struct mmc_host.cd_debounce_delay_ms`: not present in LineageOS -> AYN stock-only change; our
  compat field is still required for the stock modules.
- wakeup.c: no extra GPIO include in LineageOS -> the CRC difference is AYN stock-only; still required.
- of/address default-flags bus: LineageOS keeps the LTS backport unchanged, and fixes the PCIe node in the
  device tree instead: `qcom/kalama-pcie.dtsi` has `device_type = "pci"` for `qcom,pcie@1c00000`, added
  by Qualcomm commit 238a836fc7d9 (2025-08-28, "ARM: dts: msm: Add device_type property for pcie
  nodes"). The Thor stock DT predates it. This confirms our root cause; since vendor_boot/dtbo stay
  stock, the kernel-side compat change remains the right fix for us.
- LineageOS also has an ACK 6.18.21 port (android_kernel_ayn_kernel-ack) using mainline drivers
  (ath12k, qcom-iris, q6apm, drm/msm); it cannot run the stock Android 13 vendor userspace (kgsl/sde/cnss).

## Tuner v0.1.2 (2026-12-05)
- max_map_count default 2147483642 (SteamOS/AsgardOS value; Thorch documents ARM64EC/FEX games
  exceeding 1048576). Configs still holding the old default 1048576 are raised automatically.
- New keys ZRAM_SIZE (empty = keep stock 4G) and ZRAM_MEM_LIMIT (auto = 50 % of RAM, only applied
  when ZRAM_SIZE is set; mitigates the GPU allocation failures reported in pocknix-os #198 with an
  uncapped RAM-sized zram on SM8550/8 GB). Missing keys are appended to existing configs.
- Bug found while testing: a config edited on the device had no final newline, so the appended
  key merged into the last line (`ZRAM_ALGORITHM=zstdZRAM_SIZE=`). Fixed by adding a newline first.
- Verified on the Thor (3 boots): migration keeps zstd, zstd/6G/mem_limit 3595 MB active
  (mm_stat field 4), swap prio 32758; /sys/block/zram0/mem_limit is write-only (read via mm_stat).

## zstd 1.5.7 backport (kernel 6.3+ evaluation, 2026-12-05)
- Build run 47546403124 (zstd=on): config gate only ZSTD_COMMON n->y, CRC gate PASS (0 mismatches),
  no zstd compiler warnings. RAM boot (fastboot boot, not flashed): 387 modules, no CFI/Oops,
  Wi-Fi connects, zram zstd 6G active. F2FS /data is mounted without compression and incfs was not
  mounted, so zram (crypto zstd, level 3) is the only zstd user exercised on the Thor.
- scripts/zram_bench.sh, identical 522 MiB sample of real app memory (180 MiB non-zero data),
  medians, lzo-rle as control (unchanged code):

  | | zstd 1.3.1 (v1.0.0) | zstd 1.5.7 | change |
  |---|---|---|---|
  | zstd write (compress) | 2315 ms | 1808 ms | -22 % |
  | zstd read (decompress = swap-in) | 464 ms | 407 ms | -12 % |
  | zstd ratio | 3.87 | 3.87 | = |
  | lzo-rle read (control) | 262 ms | 262 ms | = |
- The first run right after boot was noisy (lzo-rle read 360 ms); repeated after 90 s idle.

## zram recompression backport (2026-12-05)
- Build run 47548908080 (zstd=on, zram_recomp=on): config gate ZRAM/ZSMALLOC m->y,
  ZRAM_MULTI_COMP; CRC gate PASS; first attempt (run 47548107270) failed only on
  ->submit_bio returning blk_qc_t on 5.15 (would have been a CFI type mismatch).
- RAM boot: built-in zram0 at 0.145 s; stock zsmalloc.ko fails with "exports duplicate symbol"
  (Exec format error), gki.modprobe ends, vendor.all.modules.ready=1, 385 modules (= 387 minus
  zram/zsmalloc), no CFI/Oops/WARNING. recomp_algorithm/recompress present.
- Synchronous swap path kept: 26622 pages swapped in/out under load with 0 block_bio_queue
  events on zram0 (254:0) -> ->rw_page is used (SWP_SYNCHRONOUS_IO), as with stock zram.
- Same 180 MiB sample, medians of 3:

  | | write (swap-out) | stored | read (swap-in) |
  |---|---|---|---|
  | lzo-rle | 1167 ms | 65 MiB | 257 ms |
  | lzo-rle + zstd recompression | 1136 ms | 65 -> 46 MiB (recompress 0.72 s) | 399 ms |
  | zstd | 1744 ms | 46 MiB | 398 ms |
- thor-tuner v0.2.0 (draft, not released): ZRAM_RECOMP_ALGORITHM / ZRAM_RECOMP_INTERVAL; loop
  marks all pages idle and recompresses those still idle one interval later. Tested on the
  live zram0 (lzo-rle + zstd, loop running). Loop detached from stdio (it held adb shell open).

## zstd level parameter (2026-12-05)
- Build run 47552046894 (zstd + zram_recomp + patches/zstd/zstd_crypto_level_param.patch):
  /sys/module/zstd/parameters/{level,page_hint}, used by new crypto contexts (zram disksize).
  RAM boot: 385 modules, no CFI/Oops/WARNING; CRC and config gates PASS.
- Same 522 MiB sample, zstd on a fresh zram device, 3 rounds (ratio = orig_data/compr_data
  incl. same-filled pages, so only comparable within this table):

  | level | write (median) | ratio | read (median) |
  |---|---|---|---|
  | 1 | ~1.8 s (noisy) | 11.10 | 420 ms |
  | 3 (default) | 1696 ms | 11.24 | 407 ms |
  | 3 + page_hint | 1824 ms | 11.27 | 409 ms |
  | 5 | 1975 ms | 11.40 | 410 ms |
  | -1 | 1476 ms | 9.49 | 325 ms |
- Result: level 3 stays. Level 1 is not faster, 5 costs ~16 % write time for +1.4 % ratio,
  page_hint has no benefit, -1 sits between lzo-rle and zstd and is beaten by lzo-rle +
  zstd recompression. Parameter kept (default unchanged), not exposed in the tuner.
- Base check: pinned ACK bd343994 is the current android13-5.15 head (2026-11-29) and
  already contains ASB-2026-11-02_13-5.15 (the tag LineageOS merged); no rebase needed.

## LZ4 v1.11.1 backport test (2026-12-05)
- patches/lz4: lib/lz4 v3 series (Wilczynski, not merged upstream) patches 01-03, 06-07, 09-12,
  upstream lz4 v1.11.1 verbatim (blob ids checked in CI). 5.15 needs for lib/lz4: absolute
  include path ($(srctree)/$(src)), -std=gnu11, -Wno-declaration-after-statement,
  -Wno-shift-negative-value (mainline warning set). Three failed CI runs taught this; CI now
  runs scripts/precheck_changed.sh (make -k on all changed dirs + includers of changed headers).
- Run 47557369827 (zstd+zram_recomp+lz4): gates PASS, RAM boot 385 modules, no CFI/Oops.
  Data integrity: 522 MiB sample written to zram with lz4 and read back, sha256 identical.
- Same sample, lzo-rle as control, 7 rounds, medians: new kernel lzo-rle read 289 ms, lz4 read
  263 ms (0.91x); old LZ4 1.8.3 kernel (run 47552046894, 5 rounds): lzo-rle 293 ms, lz4 267 ms
  (0.91x). Writes equal. -> No measurable gain on the Thor: decompression is a small part of
  the swap-in path here. Not adopted; build input lz4 stays off.
- Declined by user (2026-12-05): dm-verity try_verify_in_tasklet default, exFAT driver update
  (linux-exfat-oot), memory tuning test (min_ttl_ms, vfs_cache_pressure, lmkd), BORE.
- WALT replacement research: nobody replaces WALT on Qualcomm stock ROMs; hmbird_gki (OnePlus,
  6.6) hooks into sched-walt, hmbird proper breaks KMI; BORE runs next to WALT on 5.15 GKI
  (OnePlus NMS kernels) without published measurements.
- Our zram (android15-6.6 driver) uses per-CPU local_lock streams, so it is not affected by the
  stream-mutex UI-jank regression reported for 6.15+ zram (RFC 2026-08).

## zram workload model and v1.1.0 (2026-12-05)
- scripts/zram_scenarios.sh: 512 MiB samples mixed from real app memory (sample.bin), Winlator
  DXVK/Wine DLLs (x86/ARM64EC code), /system/lib64 (ARM64 code) and /dev/urandom (already
  compressed data, worst case); mixes are assumptions. Ratios (lzo-rle / zstd): Winlator 2.2/2.4,
  Switch 1.6/1.7, retro 3.6/4.2, Android game 1.9/2.1, background apps 7.4/10.5, worst case
  1.1/1.1. Mix (lzo-rle + zstd recomp) reaches the zstd ratio; swap-in of recompressed pages
  as zstd (Winlator: lzo-rle 391 ms, mix 518 ms, zstd 684 ms per 512 MiB). Usable memory with
  RAM 7.0 GiB: stock 8.5-10.5 GiB, v1.1.0 + 6G zram 9.1-12.4 GiB; most of the gain is 6G vs 4G.
- Run 47559176841 (commit b6e5ebd, zstd+zram_recomp on, lz4 off): gates PASS, RAM boot 385
  modules, 0 errors; flashed to boot_a (user approval), boot.img sha256 acb9ca2a...
  v1.0.0 boot_a saved as device/backup/boot_a_v1.0.0.img (c2ec48a9...). Tuner v0.2.0 live:
  lzo-rle 6G + recomp zstd, mem_limit 3.5 GiB. AYN's pservice recreates /data/swap.img (4 GiB,
  prio 0) ~30 s after boot_completed (swapoff, rm, dd, mkswap, swapon) - not a regression.
- Release v1.1.0 (boot.img, Image, thor-tuner-v0.2.0.zip, SHA256SUMS).

## zram algorithm matrix (2026-12-05, v1.1.0 kernel)
- scripts/zram_scenarios.sh, 6 scenarios x 10 variants x 2 rounds. Available in the kernel and
  in zram: lzo, lzo-rle, lz4, zstd, deflate (lz4hc and 842 are not built). lib/lzo in mainline
  has only safety fixes since 5.15 (2025: compression overrun fix, unlikely hints); upstream
  LZO is still 2.10 (2017): there is no newer/faster lzo-rle.
- lzo = lzo-rle (zero pages are handled by zram itself). lz4: same write, ~5-10 % faster read,
  1-7 % worse ratio. zstd: +7-40 % ratio, ~1.5x read, ~1.6x write. deflate: <= 1 % better
  ratio than zstd, 4-8x slower write, 1.6x slower read than zstd -> useless, also as recomp.
- Recompression: lzo-rle+zstd and lz4+zstd reach the zstd ratio with lzo-rle/lz4 write speed;
  lzo-rle+zstd writes ~0.1 s faster per 512 MiB. Best combination: lzo-rle + zstd (v1.1.0).
- Recompression times > 2.1 s were printed negative (mksh 32-bit arithmetic, fixed: computed
  in awk); deflate recompression takes ~2.8-3.2 s per 512 MiB vs ~0.8-1.0 s for zstd.
- Live, tuner v0.2.0 after boot: recompress run 1 marks idle (144 -> 144 MiB), run 2
  139 -> 112 MiB (-19 %), no kernel errors.
- Same matrix on the LZ4 v1.11.1 test kernel (run 47557369827, RAM boot), lzo-rle, lz4,
  lzo-rle+zstd, lz4+zstd: lz4 ratio identical to LZ4 1.8.3, lz4 read vs lzo-rle -2..-12 % (one
  scenario +11 %), the old LZ4 gave -4..-14 % in the v1.1.0 matrix -> same within noise.
  lz4+zstd vs lzo-rle+zstd: same ratio, no consistent speed difference. lzo-rle + zstd stays.
- Why the new LZ4 gives no gain (checked 2026-12-05):
  - LZ4_FAST_DEC_LOOP is active: upstream v1.11.1 lz4.c (blob 2ab4a114, verified in CI)
    enables it unconditionally for `__aarch64__` (no clang exception); lz4_deps.h,
    lz4_decompress.c and lib/lz4/Makefile do not override it. Forcing it is not needed.
  - The test kernel ran the new code: kernelrelease 5.15.223-android13-8-ge6b2ac6a6704 = run
    47557369827; its vmlinux.symvers differs from v1.1.0 in the LZ4 exports (other CRCs,
    LZ4_decompress_fast* removed, as the series does).
  - The series' gains are library-level single-block decoding on x86_64 under KVM (+13-27 %
    at 4K) and +10-11 % on an erofs read path; v1.11.1 without the fast loop equals today's
    LZ4. In our zram read test (522 MiB sample, ~180 MiB non-zero, zero pages need no
    decompression) decompression is estimated at ~45 ms of 263 ms (~17 %, assuming ~4 GB/s,
    not measured), so a 20 % faster decoder saves ~3 %, within noise.

## Gemini review and LTS base (2026-12-05)
- Gemini (prompt built from all findings) proposed 5 candidates; checked on the device and in
  source: rmem_max (Thor already 16 MiB via vendor init) and FUSE passthrough (already true) give
  nothing; zram writeback: benefit unproven (huge_pages ~16 MiB of 118 MiB zram live), but it found
  a real latent bug (see patches/zram/SOURCE, writeback stays off); Cortex-A715 erratum 2645198:
  facts right (Thor cpu3/4 MIDR 0xd4d, slot ANDROID_RESERVED_3 free) but the workaround adds a
  break-before-make TLB flush to every mprotect() of executable mappings on all cores (JIT/FEX/
  Box64 cost), no evidence of crashes on any SM8550 5.15 device -> not adopted. Its rejected list
  was correct; it cited some file paths that do not exist.
- Base moved to android13-5.15-lts @ f8168587f2fe (5.15.227): contains every commit of
  android13-5.15 @ bd343994 plus 400+ LTS commits; no android/ ABI file changes; header changes
  checked (comments, new inline helpers, __GENKSYMS__ guards). Google merges the lts branch into
  android13-5.15 via release tags (android13-5.15.223_r00) without extra ABI fixups.
- Whole feature chain applied locally on the lts tree before any CI run: only
  lib/decompress_unlz4.c conflicted (LTS backported the same corruption check the lz4 series
  adds) -> patch adjusted, post-image identical. ntsync mainline fixes 180a232ea780 and
  61611481f7b5 added (patches/ntsync/ntsync_mainline_fixes.patch). lz4 build input now on.
- CI: stage 1 now runs make -k and prints every compile error (new LTS code was never built with
  Clang 24). No RAM boot / flash for this build by user decision.
- Run 47571369161 (lts 5.15.227): RAM boot 385 modules, modules ready, 0 CFI/Oops/WARNING,
  NTSync, MGLRU 0x0003, baseband_guard LSM, tuner v0.2.0 (lzo-rle 6G + zstd recomp); Wi-Fi
  connects (first enable needs > 8 s); charging stops at 80 % by AYN's percent_80_charge_limit
  (not a kernel issue); zram data integrity lz4 / zstd / lzo-rle+zstd recompression: sha256 of
  the 522 MiB sample identical. Flashed to boot_a with user approval (sha256 ee5ec34e...);
  previous boot_a = v1.1.0 release (device/backup/boot_a_v1.1.0.img). swap.img active after boot.

## Newer Qualcomm WALT generations (checked 2026-12-05) - nothing portable
- Thor (sched-walt.ko, 5.15) exposes /proc/sys/walt/ incl. sched_upmigrate 95/95,
  sched_early_upmigrate, sched_pipeline, sched_asymcap_boost, sched_min_task_util_for_uclamp,
  sched_lib_name "libunity.so, libfb.so"; cgroups already have cpu.uclamp.{min,max,latency_sensitive};
  vendor perf HAL 2.3 with vendor.perf.framepacing.enable=1 (ADPF exists since Android 12).
- Qualcomm WALT sources (OnePlusOSS sm8550 / sm8650 / sm8750 kernel/sched/walt):
  - SM8550 (5.15): no pipeline.c, mvp_locking.c or smart_freq.c (pipeline logic lives in walt.c).
  - SM8650 (6.1) adds mvp_locking.c: one hook (android_vh_alter_mutex_list_add) that queues MVP
    waiters ahead of non-MVP waiters on a mutex; it does not boost the lock holder, so it is not
    priority-inheritance.
  - SM8750 (6.6) adds pipeline.c (lists of the heaviest top-app threads and pipeline threads kept
    on big cores; no game->render->SurfaceFlinger chain detection found) and smart_freq.c
    (per-cluster max-frequency caps by reason and by IPC level IPC_A..E, IPC from the AMU
    counter SYS_AMEVCNTR0_CORE_EL0; no memory-stall input).
- A third-party summary claimed stall-aware frequency choice, priority-inversion prevention and
  chain detection; the code shows less. None of it is portable: it lives in sched-walt.ko
  (vendor_dlkm, off limits) and needs the 6.1/6.6 vendor hooks. WALT sysctls are driven by the
  vendor perfservice at runtime, so tuner overrides would be overwritten and are unmeasured.

## Review of remaining options (2026-12-05, cross-checked with a second AI agent)
Every claim was checked read-only on the device or in source. Result: v1.2.0 exhausts the
KMI-safe boot-only scope; no remaining option with >= 5 % end-to-end gain was found.

Kernel (boot only):
- Cortex-A715 erratum 2645198 (torvalds 5db568e748f6, all revisions): missing in ACK lts
  f8168587 and in the AYN stock config; CPUs 3-4 are 0xd4d r1p0; a KMI-neutral cpucap slot
  (ANDROID_RESERVED_4) exists. Not adopted: it only corrupts ESR/FAR on the next instruction
  permission fault after an X->NX change (JIT self-modifying-code detection removes write, not
  exec), while the workaround makes every mprotect() on executable user mappings a
  break-before-make + TLB flush on all cores. Revisit only on a reproducible crash with a wrong
  si_addr.
- xpad: CONFIG_JOYSTICK_XPAD=y, XPAD_FF off (as stock). ID backports / XPAD_FF only if a
  specific dock controller is not recognised or lacks rumble.
- CI: an LLD ThinLTO cache (--thinlto-cache-dir) and a cached ACK source would only shorten CI
  time (other repo: 14 min cold vs. ~17 min here); optional.
- Memory: under Winlator/Skyrim MemAvailable stayed ~1.95 GiB, PSI ~0, zram < 180 MiB, so
  zram writeback / kcompressd-type RFCs cannot give a measurable gain.
- WALT / vendor perf HAL: /vendor/etc/perf/powerhint.xml lowers upmigrate under hints
  (comments list 50/85, 40/85); 95/95 at idle is intended.

Whole system (theoretical, all partitions open):
- Thermal: kernel trips (dt) gpuss-0 95/115 C, cpu-1-0 108/110/115 C, xo-therm 78/80 C;
  all cooling devices at 0 when checked. The only possible >= 5 % lever is sustained
  performance, and only if a 20-minute load log shows throttling. Not measured: declined
  by the user (2026-12-05), so the topic is closed.
- thermal-engine: /vendor/bin/thermal-engine-v2 is installed but its service in
  /vendor/etc/init/init_thermal-engine-v2.rc is commented out by AYN; /vendor/etc/
  thermal-engine.conf is empty. Its profiles would only add throttling: normal starts CPU/GPU
  mitigation at 48 C, high at 75 C, plus a battery monitor (charge current steps from 53 C,
  big cores 1.77 GHz + GPU 414 MHz at 60 C). Enabling it costs performance; only useful for
  lower temperatures or battery protection while charging.
- GPU: frequency table ends at 680 MHz. The claim that higher clocks are blocked by
  TrustZone/AOP is unverified.
- A newer system-wide Adreno userspace driver would only matter for native Android games
  (emulators pick Turnip/AdrenoTools per app); high compatibility risk with kgsl and
  Android 13 SurfaceFlinger/gralloc.
- Rated as no gain: rebuilding vendor_dlkm with Full LTO/PGO, a 6.6+ kernel for mTHP (THP
  already measured without gain; loses AYN dual-screen/fan features), debloating GMS or
  `cmd package compile -m speed` (emulator hot paths are native/JIT; note: RAM did become scarce
  for heavy PC games, see "Modem carve-outs freed" and companion/unexpected-keyboard), a
  serdev gamepad driver, and patching pservice's 4 GiB /data/swap.img rewrite per boot
  (priority 0 vs. zram 32758, practically unused; wear only).
- Small practical lever without changes: turn off the second screen while gaming (unmeasured).

## Modem carve-outs freed in vendor_boot (2026-12-07)
- The Thor SoC is the modem-less variant: socinfo `sku=QCS_KALAMAP-3-AC`, `nmodem_supported=0x0`,
  `ro.baseband=apq`. There is no modem firmware; qcom_q6v5_pas still tried to boot
  `4080000.remoteproc-mss` on every boot (`modem.mdt failed with error -2`).
- The device tree still reserved `mpss_region` (264 MiB) and `mpss_dsm_region` (51 MiB) as
  `no-map`. ABL passes both ranges as normal RAM in the memory node, so they belong to Linux.
  Only `remoteproc-mss` references them; dtbo overlay 51 (androidboot.dtbo_idx) does not touch them.
  Mainline `qcs8550.dtsi` (v6.15) keeps the same reservations, so there is no upstream variant.
- Kernel 5.15 skips reserved-memory nodes with `status = "disabled"` (drivers/of/fdt.c,
  `__fdt_scan_reserved_mem`), so no kernel change is needed.
- `scripts/patch_vendor_boot_dtb.py` sets `status = "disabled"` on both regions and on
  `remoteproc-mss` in DTB 6 (androidboot.dtb_idx) of `vendor_boot_a` (user override of the
  vendor_boot rule). Only the DTB block and the header dtb_size change; the edit grows the
  block by 56 bytes, which fits the 72 spare bytes of its page-aligned slot, so the ramdisk,
  bootconfig and AVB footer keep their offsets. `q6_mpss_dtb_region` (512 KiB) is left alone
  because it would not fit.
- Result: MemTotal 7361620 -> 7683548 kB (+314 MiB), no modem boot attempt, Wi-Fi, audio DSP,
  speaker EQ, both screens, fan, controls, Bluetooth and charging OK. `scripts/verify_nomodem.sh`
  wrote and verified 20 x 256 MiB in tmpfs (swap fully cycled): 0 mismatches, no kernel errors.
- Not changed: camera (8 MiB) and CVP (7 MiB) regions (their drivers are loaded and bound),
  the Trusted UI VM region (65 MiB, qvirtmgr starts `trustedvm`), and the "reusable" CMA regions
  (already usable by Android).
- Command (check `androidboot.dtb_idx` in /proc/bootconfig first; 6 on this device):
  `scripts/patch_vendor_boot_dtb.py vendor_boot_a.img vendor_boot_a_nomodem.img 6 /reserved-memory/mpss_region@89800000 /reserved-memory/mpss_dsm_region@d4d00000 /soc/remoteproc-mss@04080000`
- Slot b holds an older vendor_boot (only some `qcom,level` values differ in DTB 6); it was patched
  the same way from its own dump and written to `vendor_boot_b` (readback sha256 verified, not booted).
- Back to stock: `fastboot flash vendor_boot_a device/backup/vendor_boot_a.img` (slot b: `vendor_boot_b.img`).

## RAM options with zstd as the goal (2026-12-08)
- KGSL page pools (/sys/kernel/debug/kgsl/mempools): 189500 pages (740 MiB) right after
  gaming, of which 25600 (100 MiB) are reserved; hours later the pool had shrunk on its own to
  82223 pages. `echo 2 > drop_caches` cut it to the reserve (-221 MiB), MemAvailable unchanged
  (dentry/inode cache dropped too). The kernel shrinker returns the pool by itself; no tuner
  action. KGSL process reclaim (QCOM_KGSL_PROCESS_RECLAIM) is compiled out in AYN's kgsl.
- zstd dictionary pre-test (laptop, python zstandard 0.25): 868 MiB of real non-same-filled
  zram pages (read-only dd of /dev/block/zram0, sample deleted afterwards), half for training:
  zstd-3 ratio 5.01; with a 16/64/112 KiB dictionary +0.7/+3.3/+4.7 %; trained on older pages
  (drift split) +0.2/+2.2/+3.4 %; zstd -1 with dictionary is 8-9 % worse than zstd-3.
  -> The algorithm_params/dict backport (6.12 backend API) is not worth it.
- zstd as primary algorithm: final density equals lzo-rle + zstd recompression; it only wins
  for pages younger than the recompression window, at ~1.75x swap-in cost. Shorter window
  instead: one recompression pass took 1150 ms, idle marking 40 ms (one thread, 1.1 GiB data).
  Tuner default ZRAM_RECOMP_INTERVAL 300 -> 60 s (pages repacked after 1-2 min instead of
  5-10 min; estimate: ~150-200 MiB less zram RAM while a game swaps ~3 GiB in 10 min).
- SVE/SVE2: not reported by the CPU (no sve in /proc/cpuinfo, no /proc/sys/abi/sve_*), gated
  above EL1 (Gunyah/TZ); no AYN changelog up to 1.0.0.377 mentions it. Kernel already has
  CONFIG_ARM64_SVE=y. Not unlockable from boot/vendor_boot.
- Not pursued (user decision 2026-12-08, effort not worth ~20-30 MiB): zstd dictionary support
  and a zstd 1.6.0 import with the scalar AArch64 decoder patches (#4413/#4414/#4418, merged
  2025, part of v1.6.0). No kernel build was made.
- Other memory found on the device (2026-12-08), not changed:
  - Unused no-map carve-outs: cdsp_region 32 MiB + q6_cdsp_dtb 0.5 MiB (no cdsp remoteproc;
    only adsp and spss exist), camera_region 8 MiB (no camera), cvp_region 7 MiB (EVA, camera
    use); splash_region 43 MiB stays reserved after boot (/proc/iomem). Changing them needs
    vendor_boot again; the DTB slot has only 16 bytes left, so nodes would have to be removed
    (fdtrm) instead of disabled, after checking their phandle users.
  - CMA 616 MiB total, only ~89 MiB held by drivers (mem_dump 48 MiB for memory_dump_v2/cnss2);
    the rest serves movable pages, so it is not lost. PinnerService pins 133 MiB of code that
    system_server and the GPU compiler use anyway.
  - zram writeback (CONFIG_ZRAM_WRITEBACK, off) is the largest remaining system-side lever
    (estimate 200-400 MiB under game load); /data/swap.img (4 GiB, prio 0) already exists.
- Reviewed proposal list ("hyper-optimized 5.15" plan), not adopted: le9 (keeps file cache,
  same idea as the declined min_ttl_ms test), -march/-mtune ISA flags (kernel uses no SIMD
  registers), Full LTO (declined), arm64 string routines (5.15 memcmp already from Arm
  optimized-routines 2021), KFENCE (63 objects, ~0.5 MiB), BBRv3/CAKE (declined; BBR only
  helps the sender), AutoFDO (PGO excluded), zram dedup (~5 % on Android swap, never merged),
  KSM (needs MADV_MERGEABLE; process-wide merging only in 6.4+).

## Fan curve and efficiency point, measured (2026-12-08)

Setup: AYN's own stress services (`com.odin.settings/com.ro.settings.service.test.CpuStressService`
and `GPUStressService`, started as root with `am start-foreground-service`), on battery (power =
`current_now` x `voltage_now`, 1 Hz), AYN performance mode 1, fan driven through
`/sys/class/gpio5_pwm2/{state,duty}` (duty of period 50000). Scripts and raw CSVs are not committed.

Pitfalls found on the way:
- AYN's settings app (system uid) rewrites the fan every few seconds, switches it off when the lid
  is closed or the screen goes off, and makes `state`/`duty` mode 0666 again. `chmod 0644` alone is
  not enough; the controller re-asserts its value and re-locks the files.
- `kgsl-3d0/max_pwrlevel`/`min_pwrlevel` are read-only (0444); `max_clock_mhz` caps the GPU
  (verified: gpuclk follows 220...680 MHz).
- core_ctl parks cpu6/cpu7 when idle; sched_setaffinity to only parked CPUs returns EINVAL
  (toybox `taskset 80`). For pinned tests set `cpu3/core_ctl/min_cpus=4`, `cpu7/core_ctl/min_cpus=1`.
- The CPU hotspot sensors (cpu-1-*) jump by ~30 K within 1 s under load and show single-sample
  spikes to ~95 C during a GPU-only load; a fan controller must filter them.

Fan, CPU+GPU full load (~12-14 W): even at 100 % (14 400 rpm) the GPU reached 90 C after ~4 min
(CPU hotspot 95 C, xo-therm 60 C). This load is not sustainable on the Thor at any fan speed.

Fan, GPU-only load at 680 MHz (game-like, ~7-8 W), ~4 min per step:

| duty | rpm | GPU max | xo-therm |
|---|---|---|---|
| 100 % | 14 400 | 82.8 C | 55.5 C |
| 60 % | 10 900 | 83.2 C | 58.0 C |
| 40 % | 8 500 | 87.6 C | 61.5 C |
| 25 % | 6 300 | 89+ C, still rising (abort) | 65 C |

Above 60 % the fan buys ~0-2 K; below 40 % the GPU does not reach equilibrium below its 95 C trip.
Rates: GPU-only load without fan +0.4 K/s (63 -> 79 C in 42 s); after the load stops, 100 % fan
cools 89 -> 58 C in 14 s, so short pauses drop the temperature fast (hence a hold time).

Efficiency (fan 60 %, one-minute steps, dynamic power = total - 1.44 W idle). CPU work = sha256 of
16 MiB in tmpfs, one pinned worker per core of the cluster:

| cluster cap | work/s | dyn W | work/J |
|---|---|---|---|
| policy0 x3 @ 1228800 | 33.9 | 0.80 | 42 |
| policy0 x3 @ 2016000 | 53.7 | 1.32 | 41 |
| policy3 x4 @ 1536000 | 107 | 1.90 | 56 |
| x4 @ 1920000 | 127 | 2.30 | 55 |
| x4 @ 2323200 | 147 | 2.83 | 52 |
| x4 @ 2707200 | 166 | 3.96 | 42 |
| x4 @ 2803200 | 171 | 3.98 | 43 |
| policy7 x1 @ 2092800 | 41.9 | 1.52 | 28 |
| policy7 x1 @ 2841600 | 53.3 | 2.07 | 26 |
| policy7 x1 @ 3187200 | 58.6 | 4.65 | 13 |

GPU (AYN GPU stress, 99 % busy; performance proxy = clock x busy, i.e. assumes clock-bound work):

| cap MHz | dyn W | perf/W | GPU max after 1 min |
|---|---|---|---|
| 220 | 1.39 | 156 | 52.8 C |
| 401 | 2.37 | 168 | 58.0 C |
| 475 | 3.51 | 134 | 62.7 C |
| 550 | 4.05 | 134 | 69.8 C |
| 615 | 4.71 | 129 | 72.6 C |
| 680 | 5.74 | 117 | 80.5 C |

Knees: the 4-core cluster above 2323200 (+16 % work for +41 % power), the prime core above 2841600
(+10 % for +125 %; at the 3187200 step the core averaged only 2.7 GHz, so this point is uncertain), the GPU above 550 MHz (+24 % clock for +42 % power; 401 MHz is the absolute
perf/W optimum but costs 41 % of the clock). policy0 (3 small cores) is flat (no cap).

Result, thor-tuner v0.3.3:
- `fan.sh` (zcfan logic, https://github.com/cdown/zcfan): hottest CPU/GPU sensor, lower of two
  consecutive readings (spike filter), levels `55:15 62:20 68:30 74:40 79:60 84:80 88:100`
  (C:duty %), up at once, down only 4 K below the level's trip point after 15 s at that level,
  off below 48 C (on again at 55 C), unreadable sensor = 100 %, 1 s poll with shell builtins,
  re-asserts after AYN interference, watchdog restart, hands the fan back to AYN when switched off.
- `efficiency.sh`: caps policy3 2323200, policy7 2841600, GPU 550 MHz; only lowers limits and
  re-applies them every 5 s after AYN performance mode changes; off restores AYN's limits.
- Both default off in the shipped config; switch with `fan.sh on|off|toggle` and
  `efficiency.sh on|off|toggle`.
- Verified on the device (2026-12-09, both active, GPU stress 4 min): fan 0 -> 15 % at 57 C,
  20 % at 62 C, 30 % at 68 C; with the 550 MHz cap the GPU settled at ~68 C at 30 % duty
  (6 600 rpm) instead of 81-83 C at 60-100 % uncapped. CPU sensor spikes to 82 C did not move the
  fan. After the load: 30 -> 15 % within 5 s, off at <48 C. AYN's app still writes the fan for
  <1 s now and then (visible as single samples); the controller restores its value within 1 s.
  Mode change in AYN's UI (1 -> 2): pservice raised policy3/7 to 2803200/3187200, the profile
  lowered them again within the same second; the GPU cap stayed. Note: mode 2 pins scaling_min
  to the maximum, so the cores then sit at the capped clocks permanently; the profile saves the
  most in mode 1, where the governor still scales. (`settings put system performance_mode`
  alone does not make pservice rewrite the limits.)
- v0.3.4 adds a second profile "max" at the measured performance-per-watt optimum (policy3
  1920000, policy7 2092800, GPU 401 MHz); `efficiency.sh toggle` cycles off -> eco -> max -> off
  (quick settings tiles "Fan curve" and "Efficiency" in Thor Tiles, lucker6/thor-speaker-eq
  v0.2.1). Verified on the device: each step sets/restores the limits (AYN mode values
  2803200/3187200/680 back when off).

## Review of 32 community projects (2026-12-09)

Source: a user-supplied list (AI-written). All 32 repositories exist; code read at their HEAD on
2026-12-09 (e.g. ayn-thor-guard 6c1a46c, AynRamScript 131b756, ClusterTune eaa4f55, armada
2f002dc, pocknix-os d140cda). Device checks read-only unless stated. Corrections to the list:
"pservice caps the GPU at 401 MHz" was our own "max" efficiency profile; zram held 8.5 MiB of
huge pages (mm_stat), not 2.04 GiB; TurnipZ's +15-49 % compare TurnipZ v0.3.0 with v0.5.0 docked
at 1620p/3240p, not other drivers (no source in the repo, only release zips).

lmkd kill line (from AynRamScript research/lmkd/ANALYSIS.md, QTI lmkd LA.QSSI.13.0.r1-10700):
- CRITICAL_KILL needs a 70 ms full PSI stall (perfconfigstore `nstrat_psi_complete_ms=70`) and
  free pages < `nstrat_wmark_boost_factor` (4) x (highest zone high watermark + protection);
  cache is never counted (`cache_percent` unset). Kills go down to adj 50.
- Thor (8 GB, one Normal zone): high = 24408 pages -> line = 4 x 24408 x 4 KiB = 381 MiB.
  The watermark comes from Android: system_server sets `sys.sysctl.extra_free_kbytes=24300`
  (from the display size), init runs /system/bin/extra_free_kbytes.sh -> watermark_scale_factor
  56 (kernel default 10 would give ~105 MiB).
- Measured: 41 kills since boot, all in the first 40 s after boot, down to adj 100 (visible),
  with 3-4.4 GiB file cache and 5.6 GiB swap free. None during use in the next 7.5 h.
- iReported504/ayn-thor-guard sets `device_config lmkd_native use_new_strategy=false` and
  `critical=201` (reload via kill_timeout_ms). Checked in AOSP android13 lmkd.cpp: the old
  strategy (mp_event_common) kills at level_oomadj[level]; critical=201 spares adj <= 200
  (visible apps on both screens). Reversible; measured and adopted as thor-tuner option on
  2026-12-09 (see "lmkd protection measured" below). Its Underclock refuses non-stock kernels; its
  Sound part would stack with thor-speaker-eq.
- Lowering watermark_scale_factor would lower the line but wakes kswapd later (longer stalls);
  pocknix's Linux value 125 would raise the line to ~1.5 GiB on Android. Not adopted.

dma-buf page pools, measured 2026-12-09 (launcher in front, KernelSU root):
| Step | pools | MemFree | MemAvailable | Cached |
|---|---|---|---|---|
| before | 382 MiB | 182 MiB | 5412 MiB | 4554 MiB |
| `drop_caches=2` (0.4 s) | 0 | 2789 MiB | 5433 MiB | 2784 MiB |
| `compact_memory` | 0 | 2790 MiB | 5435 MiB | 2784 MiB |
| `drop_caches=1` | 0 | 4416 MiB | 5439 MiB | 1179 MiB |
- The pools have a shrinker: `drop_caches=2` empties them, so kswapd also reclaims them under
  pressure. They are counted neither in MemAvailable (+21 MiB only) nor as free by lmkd.
- `drop_caches=2` is not cache-neutral: evicting inodes also dropped 1.77 GiB of page cache.
  5.15 has no per-shrinker control, so a pool cleanup always costs file cache. Still 0 MiB after
  45 s idle; refill happens when a game allocates and frees GPU memory.
- Possible use: one cleanup after a game exits (as AynRamScript 8.3 does), so the next game
  starts with ~400 MiB more free pages above lmkd's line. Benefit during play unproven.

ART GC (userfaultfd / CMC):
- The firmware's ART is the Android 13 one: android13-release has no mark_compact.cc, so no
  CMC. All APEXes are flattened (`ro.apex.updatable` empty, /system/apex/* are directories), so
  the device gets no Mainline/Play module updates at all. Fawrz/Thrawl's `enable_uffd_gc_2` flag
  does nothing here.
- android14-release ART needs kernel >= 5.13 for MREMAP_DONTUNMAP (5.15 is fine) and is gated by
  `ro.dalvik.vm.enable_uffd_gc` / `persist.device_config.runtime_native_boot.enable_uffd_gc`.
  A retrofit would mean replacing the whole flattened ART (framework ABI, boot image, odrefresh)
  through a root mount before zygote: bootloop risk. Gain is bounded by the Java heaps:
  Dalvik PSS 143 MiB over all processes at idle; emulators allocate mostly native/GPU memory.
  Not pursued.

Other results:
- Battery: under the 80 % limit the gauge's charge_full drifts up (AsgardOS measured ~50 mAh per
  day); this device reads 6230 mAh vs 5938 mAh design. A full charge now and then re-anchors it.
  AYN already offers the 80 % limit and bypass charging (`is_charging_separation`).
- Underclock values of ClusterTune, pocknix and Thor Guard (e.g. 2323200 / 2092800) match our
  measured efficiency points.
- KonaBess repacks vendor_boot: back up the current vendor_boot_a (modem carve-out
  patch) first; the DTB slot has 16 bytes left. KonaBess-Configs for 8 Gen 2 target phone SKUs
  (719 MHz table); the Thor has 9 levels up to 680 MHz.
- Vela (FSR 4 on the NPU) uses QNN HTP v73 over FastRPC on the cDSP: keep the cdsp carve-out.
- armada-turnip carries A740 patches with provenance (e.g. sparse-sync workaround for A740
  translation-fault storms, dp4acc const src); an AdrenoTools build with them would be possible.
- AYN PServer (`PServerBinder`, root, u:r:pservice:s0) accepts commands from any app without a
  caller check (ClusterTune docs); SELinux is permissive on the stock firmware.
- Pulse, ClusterTune and Encore also write CPU limits: do not run them together with the
  efficiency profile.
- Not applicable: SmoreTweaks (its kernel modules and GMU firmware turned out byte-identical
  to stock, its pservice only removes AYN's clock floors/caps, GPU OC patches vendor_boot by
  byte replacement; techniques kept in docs/references/smoretweaks-thor.md), LMKD-Killer (thresholds of the unused PSI path, persistent device_config),
  Thrawl/zram-swap-manager/SwapBoost (swap priorities already right: zram 32758, swap.img 0),
  zram-lkm (declined), Encore (no sched_lib on this WALT), mainline kernel patches of
  pocknix/armada/AsgardOS (ufs-qcom is a vendor module here), Linux distributions as a base.

## lmkd protection, Turnip R1, PServer and DDR floor (2026-12-09)

### lmkd protection measured
Test (`scripts/lmk_fill.sh`): an emulator in front (adj 0), a browser and a second emulator in
the background, then a tmpfs filled with /dev/urandom in 256 MiB steps until MemAvailable < 700 MiB; lmkd kills
from the `killinfo` events (fields uid, adj, minadj, rss, reason; QTI reason codes unverified).
| Run | lmkd setting | first kill at | kills | lowest minadj | in front |
|---|---|---|---|---|---|
| A | stock (new strategy) | 3.75 GiB filled, 1.6 GiB available | 17 (adj >= 910) | **0** (12 kills) | survived |
| B | `use_new_strategy=false`, `critical=201` | 4.5 GiB filled, 0.86 GiB available | 10 (adj >= 900, one system service at 500) | 201 | survived |
| C | new strategy, perf HAL `nstrat_wmark_boost_factor=2`, `psi_scrit_complete_stall_ms=800` | 3.75 GiB filled, 1.85 GiB available | 8 (adj >= 910) | 50 | survived |
- B keeps cached apps ~0.8 GiB longer and never goes below adj 201 (visible apps, keyboard).
  A allowed kills down to adj 0 (12 of 17 kills had minadj 0: the 400 ms "super critical"
  stall path). C removed those adj-0 kills but still allows adj 50 and kills at the same point
  as A (the PSI stall triggered, not the watermark line).
- Limits: synthetic load, stopped at ~600 MiB available, so the case "only visible apps left"
  was not reached. There the protection means longer stalls and finally the kernel OOM killer.
  C ran right after a reboot (cache full, only zram active, 5.6 GiB swap free): not fully
  comparable with A/B.
- Decision: thor-tuner v0.3.5 `LMKD_PROTECT` (lmkd.sh on|off|toggle, applied at every boot via
  device_config, repo default 0, device 1) and `LMKD_WMARK_BOOST_FACTOR` / `LMKD_SCRIT_STALL_MS`
  (post-fs-data.sh bind-mounts a changed copy of /vendor/etc/perf/perfconfigstore.xml; only used
  with LMKD_PROTECT=0; empty = stock). Verified: the bind mount is in place before the perf HAL
  starts (post-fs-data 2.85 s, perf-hal-2-3 3.43 s), but lmkd starts at 1.57 s, so service.sh
  reloads lmkd once (kill_timeout_ms toggle) when the copy is mounted.
- Quick settings tile "Keep visible apps" in Thor Tiles 0.2.2 (lucker6/thor-speaker-eq).
- A list inside the quick settings panel like AYN's "performancemode" tile is not possible for an
  app: that tile is built into AYN's SystemUI, and for app tiles Android 13 collapses the panel
  whenever `TileService.showDialog()` is used (`mHost.forceCollapsePanels()` in
  SystemUI TileServices.onShowDialog, android13-release).

### AYN PServer (no root needed)
- `service call PServerBinder ...` from adb fails ("does not exist"): the binder has no
  interface descriptor, which `service call` needs. Apps use raw `IBinder.transact(0, ...)` with
  `writeStringArray({command, "1"})`; with "1" **only the first line** of the output comes back
  as a byte array (measured with an app_process test client: "echo a; echo b" returns "a\n";
  a 13.9 KB single line and a 300-byte command go through). Thor Tiles 0.2.2 appended the exit
  code on a second line and therefore showed an error on every tap although the command ran;
  fixed in f7d7cec by packing "<rc>\036<output, newlines as \037>" into one line. Commands run as root in `u:r:pservice:s0`; on this firmware
  SELinux is permissive, so the avc denials (adb_data_file, device_config_service) are only
  logged. On an enforcing firmware these commands would fail.
- Thor Tiles 0.2.2 uses PServer first (else KernelSU su, never both for one command) and starts
  thor-tuner's service.sh at boot through PServer if KernelSU did not (guard property
  `sys.thortuner.started`). Verified: tile taps toggle lmkd protection with commands running in
  the pservice context. The speaker EQ still needs KernelSU (module mounts its audio files).
- Stock pservice embeds the per-mode shell commands (CPU min/max, GPU min_pwrlevel, DDR floor,
  `setprop persist.sys.product`, `chmod 0666 /sys/class/qcom-battery/restrict_*`) and
  `sh /data/boot_start.sh &` (boot hook, not tested).

### DDR floor of AYN's performance mode
- In `performance_mode=1` pservice writes 4224000 to
  `/sys/devices/system/cpu/bus_dcvs/DDR/soc:qcom,memlat:ddr:gold/min_freq` (the binary also
  writes 4224000 to `DDR/hw_min_freq`; mode not identified). Measured: DDR stays at 4224 MHz even at idle; with the floor at 547000 it
  drops to 547-768 MHz within 1 s (LLCC 300 MHz), the memlat governor raises it on demand.
  Correction (2026-12-09): that drop only happens with the screen off.
- Power test on battery (USB unplugged, wireless ADB, idle home screen, A/B alternated 3x,
  1 Hz samples of battery current_now/voltage_now and DDR cur_freq):

  | Screen | gold memlat floor | Current | Power | DDR cur_freq |
  |---|---|---|---|---|
  | on | 4224000 (AYN) | 370 mA | 1.57 W | 4224 MHz |
  | on | 547000 | 363 mA | 1.53 W | 4224 MHz (all bus_dcvs voters at 547 MHz) |
  | off | 4224000 (AYN) | 85 mA | 0.36 W | 4224 MHz |
  | off | 547000 | 80 mA | 0.34 W | 693 MHz average |

  With the screen on, another voter outside bus_dcvs (most likely the display path) keeps DDR
  at 4224 MHz, so the floor changes nothing; with the screen off DDR drops, but the difference
  (~18 mW) is smaller than the round-to-round spread (62-111 mA per round), and a normal
  screen-off device suspends anyway (wireless ADB kept it awake here). Not worth changing.
  Two earlier runs were invalid (screen went off: `svc power stayon` only works on a charger;
  a `dumpsys power` call per sample raised DDR by itself).

### Turnip: StevenMXZ v27.0.0-R1 vs. armada patches
- Release v27.0.0-R1 (2026-10-19, tag b3b32ad, workflow build_turnip.yml): `Turnip_v27.0.0-R1.zip`
  (sha256 07938ef8..., = GitHub digest) = Mesa main `f28352d1` (2026-10-19, "27.0.0-devel
  (git-f28352d117)" in the .so, Vulkan 1.4.363), KGSL, Android/NDK, with only: revert of
  `a70d2af5` "tu/a6xx: Work around D32S8 EARLY_Z_LATE_Z hang" (2026-07-13, i.e. a hang
  workaround removed) and `has_early_preamble=False` for a7xx_gen1 (A720/725/730, not A740).
  `-Oneui` adds `enable_tp_ubwc_flag_hint` for the A740/X1-85 group. Gen8_V38 builds are A8xx.
- No armada patch is in R1. Later StevenMXZ builds (v40) contain mutable UBWC (~armada 0011)
  and the mesh/compute series (~0020-0023) but restrict mesh shaders and half-wave subgroups
  to A8XX (`a8xx/0002`), i.e. off on the A740.
- armada-turnip builds for Linux/msm (`-Dfreedreno-kmds=msm`, x11/wayland), Mesa 3cab3758
  (2026-12-04). The A740-relevant patches 0001 (sparse sync), 0010, 0011, 0012, 0019, 0020
  (mesh emulation), 0021 (half-wave), 0025, 0027, 0028 apply in sequence to R1's Mesa
  f28352d1 without rejects: 4 hunks with fuzz (0020: 3, 0027: 1), the rest exact or offset.
  On armada's own Mesa they apply without fuzz. Whether 0001 matters on KGSL is unverified.
- Age: the armada patch files were added 2026-11-29..2026-12-08 (GitHub history of
  packages/armada-turnip/patches), based on WinNative-Emu/Drivers c71f600, Vauzi-17/710
  6828465, batocera and armada's own work (0012, 0019, 0025, 0027 tested on A740), on Mesa of
  2026-12-04. R1 (Mesa 2026-10-19) is older than all of them. StevenMXZ's later A8XX-only
  scoping of mesh/half-wave (a8xx/0002, 2026-11-30) carries no stated reason.
- Test builds (manual workflows turnip.yml / vkd3d.yml, drivers/): Turnip = StevenMXZ's
  Android/KGSL recipe without the D32S8 revert + the ten armada patches, on armada's Mesa and on
  R1's Mesa (patch and NDK-fix steps checked locally on both trees); vkd3d-proton v3.2 + armada's
  two vkd3d patches (both apply unchanged), x64/x86/arm64x as Winlator .wcp (tar.zst with
  profile.json, system32/, syswow64/, format read from the installed contents and
  Arihany/WinlatorWCPHub packing.sh).
- Results (runs 48286454797 / 48286459017): Turnip on armada's Mesa builds (AArch64, "Mesa
  27.0.0-devel (git-3cab3758c7)", NEEDED only Android system libraries). On R1's Mesa the build
  fails in tu_cmd_buffer.cc: armada's 0020 (mesh emulation) was rebased onto December Mesa API
  (`tu_cs_wge_cntl`, `tu_program_state`); the 3 fuzzy hunks were the warning. vkd3d builds;
  x64 .wcp = x64 + x86 DLLs, ARM64EC .wcp = arm64x (PE machine 0xaa64) + x86; the installed
  WCP Hub ARM64EC package has 0x8664 DLLs, so whether Winlator loads arm64x is untested.
  Device tests pending.
- StevenMXZ Turnip v27.0.0-R3 (release v40, 2026-11-23, zip sha256 3a3da776..., Mesa c5ef4bdf of
  2026-11-23, repo commit 4b796491): one driver for a6xx-a8xx. Of armada's ten A740 patches it
  only has a mutable-UBWC change (Vauzi's, an older and different version than armada's 0011,
  without its component-swap guard); mesh emulation and half-wave subgroups are scoped to A8XX
  (a8xx/0002), so the A740 does not get them; the D32S8 workaround revert is applied to all
  chips. Its Android helpers target newer platforms (IMapper5 gralloc and the AHB usage path of
  Android 16's loader, gmsm check removal for A8XX gralloc, a7xx_gen1 quirks not used by the
  A740). Useful for us: the KGSL context recovery patch (a6xx/0002, applies on top of armada's
  patches) -> turnip.yml builds a second variant "armada+recovery" (run 48288414092, both OK).

### AYN-Thor-Tweaks (ItsRetroPup @813412c)
Only README.md and "AYN Thor Audio Fix.tar" = a JamesDSP 1.6.14 preset: GraphicEQ identical to
Joey's curve used by thor-speaker-eq, stereo widener width 2.0, post gain +15 dB, limiter
-0.1 dB; the only difference is the limiter release (60 ms vs. 500 ms in Joey's preset).
Nothing to adopt without a listening test.

## zstd 1.6.0 and lz4k modules, RAM boot test (2026-12-09)
- Test kernel run 48291470245 (build inputs zstd=1.6.0, zram_lkm=on; 5.15.227-android13-8-g853bf5e04295,
  boot.img sha256 de28b638...), started with `fastboot boot`, nothing flashed. Gates PASS; checks OK:
  no CFI or new module errors (the glink_touch symbols are missing on stock too), Wi-Fi with IP,
  both displays, no modem, MemTotal 7683552 kB, verify_nomodem.sh 5 GiB memory test PASS.
- lz4k/lz4kd/lz4k_oplus (misaka5202/zram-lkm v0.1.7 built against this kernel, 32 __versions
  entries each) load and register as crypto algorithms; zram accepts them.
- zram_bench.sh, same 522 MiB sample (sha256 2526479c...), 7 rounds, averages:

  | Kernel | Algorithm | Ratio | Write | Read |
  |---|---|---|---|---|
  | v1.2.0 (zstd 1.5.7) | lzo-rle | 2.73 | 1212 ms | 398 ms |
  | v1.2.0 (zstd 1.5.7) | zstd | 3.87 | 1799 ms | 600 ms |
  | test (zstd 1.6.0), settled | lzo-rle | 2.73 | 1352 ms | 399 ms |
  | test (zstd 1.6.0), settled | zstd | 3.87 | 1879 ms | 610 ms |
  | test, first run after boot | lz4k | 2.62 | 1374 ms | 357 ms |
  | test, first run after boot | lz4kd | 2.63 | 1377 ms | 347 ms |
  | test, first run after boot | lz4k_oplus | 2.58 | 1376 ms | 348 ms |

- zstd 1.6.0: same ratio; relative to the lzo-rle control on each kernel (write +12 %, read 0 %)
  zstd writes ~7 % faster and reads ~2 % slower, i.e. within the noise of a cross-boot
  comparison. No measurable gain; its value is the security fixes (CVE-2026-124851 and others,
  mostly in streaming/dictionary/multithreaded code the kernel does not use). Build input stays
  available, default stays 1.5.7.
- lz4k family: 4-5 % worse ratio than lzo-rle (less RAM, not more), ~10 % faster reads.
  Not useful for the RAM goal; not adopted.

## Turnip builds vs. Qualcomm, 3DMark Wild Life Extreme (2026-12-09)

Method: 3DMark 1.1.14.3, Wild Life Extreme (Vulkan, 1 run each), kernel v1.2.0, efficiency
profile off (AYN GPU limit 680 MHz), AYN fan control during each run. Driver swap: bind mount of the
Turnip `libvulkan_freedreno.so` over `/vendor/lib64/hw/vulkan.adreno.so` in init's mount
namespace (`nsenter -t 1 -m`, lazy umount to switch back; a reboot restores stock). The loaded
driver was verified per run by the inode mapped in the 3DMark process. Before each run the GPU
was cooled below 40 C (fan 100 %, then AYN's state/duty restored). Runs driven by screencap +
template match of the test tab + `input -d 0 tap`; scores read from the app's `fm_local_results.db`.

| Driver | Score | FPS | GPU avg | GPU max temp |
|---|---|---|---|---|
| Qualcomm (stock), first | 3762 | 22.53 | - | - |
| Turnip armada (run 48288414092) | 3538 | 21.19 | 660 MHz | 71.4 C |
| Turnip armada + KGSL recovery | 3537 | 21.18 | 662 MHz | 71.8 C |
| StevenMXZ Turnip v27.0.0-R1 | 3540 | 21.20 | 658 MHz | 74.2 C |
| Qualcomm (stock), control | 3771 | 22.59 | 660 MHz | 74.6 C |

- Run-to-run spread is ~0.1 % (two accidental extra runs with the recovery driver gave 3535 and
  3538; stock 3762 vs. 3771), so the ~6 % gap of all Turnip builds to Qualcomm is real.
- Same GPU clock in all runs: the gap is driver efficiency, not throttling.
- armada, armada+recovery and R1 are identical within noise in this test; the recovery patch
  costs nothing. Wild Life Extreme does not use the features the armada patches add (fp64,
  dp4a, mesh shaders, UBWC changes), so it says nothing about DXVK/vkd3d compatibility, where
  Turnip is used because Qualcomm's driver lacks features or has bugs.
- Pitfall: a background app (Eden) that has the driver mapped makes a plain `umount` fail with
  EBUSY; use `umount -l`.

## Turnip builds in Winlator / Skyrim LE (2026-12-09)

Method: Winlator (com.winlator.vanilla) with Proton 10 arm64ec, Skyrim Legendary Edition via SKSE,
1280x720, the same ~2 min route per driver, driver chosen in the Winlator container (verified by the
`libvulkan_freedreno.so` path mapped in TESV.exe). Efficiency profile off (GPU max 680 MHz), AYN fan
control. Logger: SurfaceFlinger `--latency` of the Winlator SurfaceView (every present timestamp)
plus 1 Hz kgsl/thermal/cpufreq/battery/meminfo samples.

| | R1 | armada | armada+recovery |
|---|---|---|---|
| played | 125 s | 154 s | 122 s |
| avg fps | 59.6 | 59.6 | 59.6 |
| 1 % / 0.1 % low fps | 59.6 / 59.6 | 54.3 / 31.4 | 53.7 / 29.8 |
| frames > 50 ms | 0 | 1 | 1 |
| GPU busy (avg clock) | 85 % (670 MHz) | 84 % (674 MHz) | 80 % (656 MHz) |
| GPU max temp | 76.1 C | 76.9 C | 75.7 C |
| battery power | 2.60 W | 3.20 W | 2.70 W |
| TESV.exe CPU | 2.03 cores | 2.01 cores | 1.88 cores |
| TESV.exe RSS max | 692 MiB | 703 MiB | 705 MiB |

- Skyrim is capped at 60 fps and all three drivers hold it; frame rate cannot separate them here.
- GPU work (busy x clock) is within ~8 % across single runs of a hand-played route, i.e. not a
  reliable difference. The power spread follows CPU (prime core) activity, not the driver.
- The single >50 ms frame of both armada builds is most likely the first run with an empty
  pipeline cache after the driver switch (R1 had been used before); unverified.
- Result: no measurable difference between R1, armada and armada+recovery in this game. A GPU-bound
  (uncapped or heavier) title is needed to rank them.
