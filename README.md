<p align="center">
  <img alt="ayn-thor-gki" src="artwork/banner.svg" width="100%">
</p>

A kernel and a small tuning module for the **AYN Thor** on **stock Android 13**, made for PC
games (Winlator, DroidDeck), console emulators and game streaming. AYN's dual-screen, fan and
controller features keep working: every stock vendor module loads unchanged, and only the
`boot` partition is replaced.

<p align="center">
  <a href="https://github.com/lucker6/ayn-thor-gki/releases/download/v1.2.0/boot.img"><img src="https://img.shields.io/badge/Download-Kernel%20v1.2.0-2f6fed?style=for-the-badge" alt="Download the kernel (boot.img v1.2.0)"></a>
  <a href="https://github.com/lucker6/ayn-thor-gki/releases/download/tuner-v0.3.4/thor-tuner-v0.3.4.zip"><img src="https://img.shields.io/badge/Download-thor--tuner%20v0.3.4-2f6fed?style=for-the-badge" alt="Download the thor-tuner KernelSU module v0.3.4"></a>
  <a href="https://github.com/lucker6/thor-speaker-eq/releases/latest"><img src="https://img.shields.io/badge/Optional-Thor%20Tiles%20%26%20Speaker%20EQ-5b6b82?style=for-the-badge" alt="Thor Tiles and Speaker EQ (separate project)"></a>
</p>

<p align="center">
  <a href="https://github.com/lucker6/ayn-thor-gki/releases"><img src="https://img.shields.io/github/downloads/lucker6/ayn-thor-gki/total?style=for-the-badge&label=Total%20downloads&color=2f6fed" alt="Total downloads"></a>
</p>

> Unofficial. Not affiliated with AYN. Flashing a kernel can brick a device: keep a backup of
> your own `boot` and a USB cable at hand. Only download from this repository's
> [Releases](https://github.com/lucker6/ayn-thor-gki/releases).

## Which download

| Download | What it is | Needed |
|---|---|---|
| **`boot.img`** (kernel v1.2.0) | The kernel, with KernelSU-Next for root built in | yes |
| **`thor-tuner-v0.3.4.zip`** | KernelSU module: zram and memory settings, optional fan curve, efficiency profiles, colour saturation and (from v0.3.5) lmkd protection of visible apps | recommended |
| [**Thor Tiles**](https://github.com/lucker6/thor-speaker-eq) (`thor-speaker-eq-tile.apk`) | Quick settings tiles for the fan curve, the efficiency profiles (list like AYN's mode tile), saturation and lmkd protection; root through AYN's stock PServer, no root grant needed | optional |
| [**Speaker EQ**](https://github.com/lucker6/thor-speaker-eq) | Speaker correction without JamesDSP (separate project) | optional |
| [KernelSU-Next manager](https://github.com/KernelSU-Next/KernelSU-Next) `KernelSU_Next_v3.4.2_33355-release.apk` | The root manager app that matches the built-in KernelSU-Next | yes, for the tuner |

## Install

Bootloader unlocked, stock Android 13 only.

1. Back up the stock `boot` of your active slot first and keep it on your PC.
2. Check the download: `sha256sum -c SHA256SUMS`.
3. Try it without writing anything: `adb reboot bootloader`, then `fastboot boot boot.img`.
4. If everything works: `fastboot getvar current-slot`, then `fastboot flash boot_<slot> boot.img`.
5. Install the KernelSU-Next manager, then `thor-tuner-*.zip` as a module, and reboot.

Back to stock: `fastboot flash boot_<slot> <your-stock-boot.img>`. Only `boot` is changed;
`init_boot`, `vendor_boot`, `dtbo` and `vbmeta` stay stock.

## What it does

| Area | Change | What you notice |
|---|---|---|
| PC games (Winlator, DroidDeck) | **NTSync** | Wine/Proton synchronise their threads through a real kernel driver instead of emulating it: smoother frame pacing in heavily multi-threaded games (remove `WINEESYNC` from the Winlator container env) |
| PC games | **`vm.max_map_count` raised** (tuner) | Games that create very many memory mappings (common under Proton) no longer crash with "out of memory" while plenty of RAM is free |
| Dual screen / multitasking | **MGLRU** | When RAM gets tight the kernel picks what was really unused longest, meant to keep e.g. the emulator on the top screen and a guide on the bottom one loaded (no clean stock comparison measured) |
| RAM (zram) | **zstd 1.5.7** (was 1.3.1 from 2017) | Same compression, but packing memory is **22 % faster** and unpacking **12 % faster**: switching back to a parked app is quicker |
| RAM (zram) | **Recompression** (a kernel 6.2+ feature, backported) + 6 GB zram (tuner) | Apps are swapped out with the fast `lzo-rle`; after 1-2 minutes unused the tuner repacks them with zstd. The same data then needs **29 % less RAM**, roughly 300 MiB freed per 1 GiB of swapped apps |
| Fan (tuner, optional) | **Measured fan curve** | Off below 48 °C, seven levels up to 100 %, with temperature and time hysteresis; above 60 % the fan gets loud but cools the GPU by only ~2 K |
| Battery and heat (tuner, optional) | **Efficiency profiles** | Caps the clocks where performance per watt drops: "Efficient" keeps 80-90 % of the speed at about 70 % of the power, "Max efficiency" is the measured optimum |
| Security | **Baseband-guard** | Even a root app cannot overwrite the modem/bootloader partitions by accident |
| RAM (tuner, optional) | **lmkd protection of visible apps** | Android's low memory killer stops at background apps and leaves the app on the second screen alone; measured: first kill ~0.8 GiB later, nothing visible killed |
| Root | **KernelSU-Next** | Root and the tuner module without patching `init_boot` |

<p align="center"><img src="artwork/zram_usable_memory.svg" alt="Usable memory per workload: stock 8.5 to 10.5 GiB, this kernel with thor-tuner 9.4 to 12.4 GiB" width="100%"></p>

<p align="center"><img src="artwork/gpu_efficiency.svg" alt="GPU clock cap: at 550 MHz 81 % of the speed for 71 % of the extra power, at 401 MHz 59 % for 41 %" width="100%"></p>

<p align="center"><img src="artwork/cpu_efficiency.svg" alt="CPU clock cap: 4 cores at 2.32 GHz do 86 % of the work for 71 % of the extra power, the prime core at 2.84 GHz 91 % for 45 %" width="100%"></p>

The charts are drawn by `scripts/make_readme_charts.py` from the measurements in
[`device/baseline/FINDINGS.md`](device/baseline/FINDINGS.md). The prime core's 3.19 GHz step averaged only
2.7 GHz in the test, so its last bar is less certain than the others.

## What has been tested

One device: the author's **AYN Thor, 8 GB** (firmware `Thor_V1.0.0.377`), on which v1.2.0 is
flashed and in daily use with `thor-tuner` v0.3.4 (zram 6 GB, `lzo-rle` + zstd recompression,
saturation 0.8, fan curve and "Efficient" profile on). Every kernel was first started with
`fastboot boot` (RAM only) and checked for module load errors, CFI faults, Wi-Fi, both screens
and memory before it was flashed. NTSync was verified in use with Winlator Proton 11.0-7.

All numbers on this page were measured on that Thor. Measured and **not** adopted because they
brought nothing measurable: other zstd levels, the I/O scheduler (bfq/mq-deadline/none within
3 %), transparent huge pages, Wi-Fi low-latency mode. LZ4 v1.11.1 is included since v1.2.0 but
gives no measurable gain. Other models (12 and 16 GB) have not been tried; please open an
[issue](https://github.com/lucker6/ayn-thor-gki/issues) with your results.

<details>
<summary><b>thor-tuner settings</b></summary>

Everything is in `/data/adb/thor-tuner.conf` (created at the first boot, edits survive updates;
keys from newer versions are appended with their defaults). Nothing runs as an app.

| Setting | Default | What it does |
|---|---|---|
| `MAX_MAP_COUNT` | `2147483642` | Mapping limit for Wine/Proton (stock 65530), the SteamOS value |
| `ZRAM_ALGORITHM` | `lzo-rle` | Primary zram algorithm (`zstd`: ~40 % more data per RAM, ~1.8x slower swap-in) |
| `ZRAM_SIZE` | empty (stock 4 GB) | zram size, e.g. `6G`; most of the memory gain comes from 6G instead of 4G |
| `ZRAM_MEM_LIMIT` | `auto` | Cap of real RAM zram may use; `auto` = 50 % of RAM when `ZRAM_SIZE` is set |
| `ZRAM_RECOMP_ALGORITHM` / `ZRAM_RECOMP_INTERVAL` | `zstd` / `60` | Recompress pages unused for one interval (kernel v1.1.0+) |
| `DISPLAY_SATURATION` | empty | Colour saturation of both screens (0.0-2.0, ThorTune's preset 0.8); tile "Saturation" |
| `FAN_CURVE`, `FAN_OFF_BELOW`, `FAN_HYSTERESIS_K`, `FAN_HOLD_S` | `55:15 ... 88:100`, `48`, `4`, `15` | Fan controller (`fan.sh on/off`, tile "Fan curve"); off by default. While on, AYN's fan settings and fan tile have no effect |
| `EFFICIENCY_CPU_MAX` / `EFFICIENCY_GPU_MAX_MHZ` | `3:2323200 7:2841600` / `550` | Profile "Efficient" |
| `EFFICIENCY_MAX_CPU_MAX` / `EFFICIENCY_MAX_GPU_MAX_MHZ` | `3:1920000 7:2092800` / `401` | Profile "Max efficiency" |
| `LMKD_PROTECT` | `0` | 1 = lmkd spares visible apps (`use_new_strategy=false`, `critical=201`, approach of ayn-thor-guard; `lmkd.sh on/off/toggle`, tile "Keep visible apps"), from v0.3.5 |
| `LMKD_WMARK_BOOST_FACTOR` / `LMKD_SCRIT_STALL_MS` | empty (stock 4 / 400) | Qualcomm perf HAL values for lmkd's default strategy (only with `LMKD_PROTECT=0`, reboot needed), from v0.3.5 |
| `EFFICIENCY_ACTIVE` | `0` | 0 off, 1 Efficient, 2 Max efficiency (`efficiency.sh off/on/max/toggle`, tile "Efficiency"); profiles only lower AYN's limits and are re-applied after a performance mode change |

Fan levels (hottest CPU/GPU sensor): below 48 °C off, 55 °C 15 %, 62 °C 20 %, 68 °C 30 %,
74 °C 40 %, 79 °C 60 %, 84 °C 80 %, 88 °C 100 %. It steps down only 4 K below a level's trip
point and after 15 s at that level, ignores one-second sensor spikes, and runs at 100 % if a
sensor cannot be read.

Note for AYN's performance modes: mode 2 pins the CPU minimum to the maximum, so with a profile
the cores sit at the capped clock all the time. The profiles save the most in mode 1, where the
clocks still scale.

</details>

<details>
<summary><b>Memory measurements in detail</b></summary>

512 MiB samples mixed from real data on the device (app memory, Wine/x86 and ARM64 code,
already-compressed data as worst case); `scripts/zram_scenarios.sh`. RAM 7.0 GiB + full zram:

| Workload (assumed mix) | Stock: lzo-rle 4G | lzo-rle 6G | zstd 6G | v1.1.0: lzo-rle + zstd recompression 6G |
|---|---|---|---|---|
| PC game in Winlator/DroidDeck | 9.2 GiB | 10.3 GiB | 10.6 GiB | 10.3 → 10.6 GiB |
| Switch game in Eden | 8.5 GiB | 9.1 GiB* | 9.4 GiB* | 9.1 → 9.4 GiB* |
| PS2/3DS/RetroArch | 9.9 GiB | 11.3 GiB | 11.6 GiB | 11.3 → 11.6 GiB |
| Android game | 9.0 GiB | 9.9 GiB | 10.2 GiB | 9.9 → 10.2 GiB |
| Background apps (2nd screen) | 10.5 GiB | 12.2 GiB | 12.4 GiB | 12.2 → 12.4 GiB |

\* zram reaches its RAM cap (50 % = 3.5 GiB) first. "→": after recompression. Swap-in of
recompressed pages is as slow as zstd (Winlator sample: lzo-rle 391 ms, mix 518 ms, zstd 684 ms
per 512 MiB); swap-out stays as fast as lzo-rle. GPU textures (kgsl) are never swapped and are
not part of these numbers. Live on the Thor: zram 139 → 112 MiB (−19 %) after the first
recompression pass.

**Best zram combination** (all 5 available algorithms and their pairings, 6 workload models):
`lzo-rle` + zstd recompression. `lzo` = `lzo-rle`; `lz4` reads fresh pages 5-10 % faster but
compresses 1-7 % worse; `deflate` compresses at most 1 % better than zstd but writes 4-8x and
reads 1.6x slower, also as recompression algorithm. There is no newer `lzo-rle`: mainline
`lib/lzo` has only had safety fixes since 5.15, upstream LZO is still 2.10 (2017).

</details>

<details>
<summary><b>Optional extras</b></summary>

**Free the unused modem memory (`vendor_boot`).** The Thor uses the modem-less SoC variant, but
its device tree reserves 315 MiB for the modem. `scripts/patch_vendor_boot_dtb.py` disables
these reservations in your own `vendor_boot` dump (+314 MiB MemTotal, measured). This changes
`vendor_boot`; back it up first and keep a USB cable ready. Details and the exact command:
`device/baseline/FINDINGS.md` (modem carve-outs).

**Recommended keyboard: Unexpected Keyboard.** Gboard keeps 100-200 MB as a protected
process. [Unexpected Keyboard](https://github.com/Julow/Unexpected-Keyboard) (F-Droid) needs
about 15 MB and, unlike HeliBoard and Simple Keyboard, works on the lower screen. A compact
QWERTZ layout and the complete settings are in `companion/unexpected-keyboard/` (manual steps or
`apply.sh` with root).

</details>

<details>
<summary><b>Releases</b></summary>

| Version | Contents |
|---|---|
| [tuner-v0.3.4](https://github.com/lucker6/ayn-thor-gki/releases/tag/tuner-v0.3.4) | `thor-tuner` only: second efficiency stage "max" (CPU 1.92/2.09 GHz, GPU 401 MHz), `efficiency.sh toggle` cycles off/eco/max for the Thor Tiles tile |
| [tuner-v0.3.3](https://github.com/lucker6/ayn-thor-gki/releases/tag/tuner-v0.3.3) | `thor-tuner` only: fan controller (`fan.sh`) and efficiency profile (`efficiency.sh`), measured curve and caps, both off by default |
| [tuner-v0.3.2](https://github.com/lucker6/ayn-thor-gki/releases/tag/tuner-v0.3.2) | `thor-tuner` only: zram recompression after 60 s instead of 300 s (new default) |
| [tuner-v0.3.1](https://github.com/lucker6/ayn-thor-gki/releases/tag/tuner-v0.3.1) | `thor-tuner` only: `saturation.sh` + `DISPLAY_SATURATION_ACTIVE` for the quick settings tile |
| [tuner-v0.3.0](https://github.com/lucker6/ayn-thor-gki/releases/tag/tuner-v0.3.0) | `thor-tuner` only: `DISPLAY_SATURATION` (kernel unchanged, use with v1.2.0) |
| [v1.2.0](https://github.com/lucker6/ayn-thor-gki/releases/tag/v1.2.0) (current kernel) | 5.15.227 LTS base (400+ stable fixes), NTSync mainline fixes, LZ4 v1.11.1; tuner unchanged |
| [v1.1.0](https://github.com/lucker6/ayn-thor-gki/releases/tag/v1.1.0) | + zstd 1.5.7, zram recompression (built-in zram/zsmalloc), `thor-tuner` v0.2.0 |
| [v1.0.0](https://github.com/lucker6/ayn-thor-gki/releases/tag/v1.0.0) | KernelSU-Next, NTSync, MGLRU, Baseband-guard, `thor-tuner` v0.1.1 |

</details>

<details>
<summary><b>Risks and limits</b></summary>

- Tested on one device (8 GB Thor, stock Android 13, firmware `Thor_V1.0.0.377`). Other
  firmware versions may ship different vendor modules; `fastboot boot` the image first.
- The stock kernel is not a plain Google GKI (see below), so Google's own GKI images do not
  work on the Thor, and neither would a kernel built without the AYN compatibility changes.
- While the tuner's fan controller is on, AYN's fan tile and per-app fan settings do nothing;
  switch it off to get them back.
- The efficiency profiles lower performance on purpose; CPU-heavy emulators (Switch, PS2,
  Winlator) can get noticeably slower with "Max efficiency".
- With `LMKD_PROTECT=1` very high memory pressure ends in longer stalls (and finally the kernel
  OOM killer) instead of lmkd closing a visible app.
- The optional `vendor_boot` change is outside the normal install and needs your own backup.

</details>

<details>
<summary><b>For developers</b></summary>

**Key finding.** The AYN stock kernel is **not** a plain Google GKI: it extends `struct
mmc_host` and has different CRCs for the wakeup-source API. A stock Google GKI image therefore
cannot load the SD-card, Wi-Fi, USB and charger modules. See `device/baseline/FINDINGS.md`.

**What is in the kernel.**
- ACK `android13-5.15-lts` (5.15.227), built with AOSP Clang 24.0.1 (r639965), ThinLTO
- AYN compatibility: `struct mmc_host` field, wakeup.c CRCs, no of/address "default-flags" bus
  (needed for PCIe/Wi-Fi); all stock vendor modules load unchanged
- KernelSU-Next v3.4.2 built in, NTSync (`/dev/ntsync`), MGLRU enabled by default,
  Baseband-guard LSM
- zstd 1.5.7 (backport from Linux 6.15) and the android15-6.6 zram driver with recompression
  (zram/zsmalloc built in)

**Build options** (`build.yml` inputs; every build passes the CRC and config gates):

| Input | Content | Default |
|---|---|---|
| `zstd` | zstd 1.5.7 library from Linux v6.15, plus `zstd.level`/`page_hint` parameters | on (v1.1.0) |
| `zram_recomp` | zram driver from android15-6.6 (multi-compression, recompression), zram/zsmalloc built in, synchronous swap path kept | on (v1.1.0) |
| `lz4` | LZ4 v1.11.1 (was 1.8.3/1.7.3), from the lib/lz4 v3 patch series that is still under upstream review | on (v1.2.0): works, data intact, no measurable gain on the Thor, kept because it does no harm |

**Approach.**
- Every assumption is measured on the device first (`device/baseline/`).
- Stock vendor modules must load unchanged: CI gates check the build against the CRCs
  imported by all 600 stock `.ko` files (`scripts/check_module_crcs.py`).
- Builds run only in GitHub Actions; before the long build, `scripts/precheck_changed.sh`
  compiles every changed directory (and every user of a changed header) with `make -k`, so one
  run reports all compile errors. Every kernel is tested with `fastboot boot` (RAM only) before
  anything is flashed.
- Benchmarks on the device: `scripts/zram_bench.sh` (fixed sample), `scripts/zram_scenarios.sh`
  (workload models, any algorithm list), `scripts/zram_workload.sh <package>` (memory of a
  running app).

**Layout.**

```
device/baseline/              stock kernel config, module lists, module CRC reference, FINDINGS.md
scripts/                      build, gate, benchmark and chart tools
configs/                      config fragments and the config-gate allowlist
patches/                      vendored upstream patches with SHA256SUMS
companion/thor-tuner/         KernelSU tuner module
companion/unexpected-keyboard/  recommended keyboard layout and settings
artwork/                      banner and charts of this page
.github/workflows/            kernel build (build.yml), weekly upstream check (update-check.yml)
```

</details>

## Credits

- [Android Common Kernel](https://android.googlesource.com/kernel/common) (`android13-5.15-lts`)
  and the AOSP Clang toolchain.
- [KernelSU-Next](https://github.com/KernelSU-Next/KernelSU-Next) for root.
- [WildKernels/kernel_patches](https://github.com/WildKernels/kernel_patches) for the NTSync
  backport to android13-5.15.
- [vc-teahouse/Baseband-guard](https://github.com/vc-teahouse/Baseband-guard).
- [zstd](https://github.com/facebook/zstd) and [LZ4](https://github.com/lz4/lz4) via their Linux
  kernel ports.
- [cdown/zcfan](https://github.com/cdown/zcfan): the fan controller follows its logic, with
  values measured on the Thor.
- The layout of this page follows
  [asa07-salihg/AynRamScript](https://github.com/asa07-salihg/AynRamScript).

AYN and Thor belong to their owners; Qualcomm and Snapdragon to theirs.

## Licence

The work in this repository (scripts, tuner, workflows, configs, documentation, measurements,
charts) is [MIT](LICENSE) licensed: use, change and share it for anything, as long as the
copyright notice stays with it. If you build on it, a link back to this repository is
appreciated.

Third-party code keeps its own licence: the `.patch` files in `patches/` and the kernel in the
Releases (`boot.img`, `Image`) are derived from the Linux kernel and are GPL-2.0; the origin of
each patch is in its `SOURCE` file.
