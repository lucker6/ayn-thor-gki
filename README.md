# ayn-thor-gki

KMI-safe GKI 2.0 kernel (`android13-5.15`, KMI generation 8) for the **AYN Thor**
(Snapdragon 8 Gen 2 / SM8550 `kalama`) running **stock Android 13**, tuned for gaming,
emulation (Winlator, DroidDeck, console emulators) and game streaming.

> Status: v1.2.0 (2026-12-05) – flashed and in daily use on the author's Thor (stock Android 13,
> slot a) with `thor-tuner` v0.3.4 (zram 6G, `lzo-rle` + zstd recompression, display saturation 0.8,
> fan controller and efficiency profile on).

## What is in it
- ACK `android13-5.15-lts` (5.15.227), built with AOSP Clang 24.0.1 (r639965), ThinLTO
- AYN compatibility: `struct mmc_host` field, wakeup.c CRCs, no of/address "default-flags" bus
  (needed for PCIe/Wi-Fi) – all stock vendor modules load unchanged
- KernelSU-Next v3.4.2 built in (manager: `KernelSU_Next_v3.4.2_33355-release.apk`)
- NTSync (`/dev/ntsync`) for Wine/Proton (remove `WINEESYNC` from the Winlator container env)
- MGLRU enabled by default
- Baseband-guard LSM (blocks writes to firmware/modem partitions from root shells)
- zstd 1.5.7 (backport from Linux 6.15) and the android15-6.6 zram driver with recompression
  (zram/zsmalloc built in)
- `thor-tuner` KernelSU module (v0.3.4): `vm.max_map_count=2147483642`, zram `lzo-rle` with
  zstd recompression of idle pages, optional zram size and RAM cap, optional colour saturation of
  both screens (`DISPLAY_SATURATION`, replaces the ThorTune app's boot receiver; no app or
  service runs; switchable with the "Saturation" tile of
  [Thor Tiles](https://github.com/lucker6/thor-speaker-eq)), optional zcfan-style fan controller
  (off below 48 C, discrete levels with temperature and time hysteresis) and an efficiency profile
  (CPU 2.32/2.84 GHz, GPU 550 MHz caps at the measured performance-per-watt knee; second stage
  "max": 1.92/2.09 GHz, GPU 401 MHz), both off by default (`fan.sh on`, `efficiency.sh on|max`;
  tiles "Fan curve" and "Efficiency" in Thor Tiles) (`/data/adb/thor-tuner.conf`); everything else was
  measured and gave no gain (FINDINGS.md)
- Speaker EQ without JamesDSP: separate project
  [thor-speaker-eq](https://github.com/lucker6/thor-speaker-eq)

## What the improvements do, in practice
| Area | Improvement | What you notice |
|---|---|---|
| PC games (Winlator, DroidDeck) | **NTSync** | Wine/Proton synchronise their threads through a real kernel driver instead of emulating it – smoother frame pacing in heavily multi-threaded games |
| PC games | **`vm.max_map_count` raised** | Games that create very many memory mappings (common under Proton) no longer crash with "out of memory" while plenty of RAM is free |
| Dual screen / multitasking | **MGLRU** | When RAM gets tight the kernel picks what was really unused longest – meant to keep e.g. the emulator on the top screen and a guide or Discord on the bottom screen loaded (no clean stock comparison measured) |
| RAM (zram) | **zstd 1.5.7** (was 1.3.1 from 2017) | Same compression, but packing memory is **22 % faster** and unpacking **12 % faster** – switching back to a parked app is quicker |
| RAM (zram) | **Recompression** (kernel 6.2+ feature, backported) | Apps are swapped out with the fast `lzo-rle`; after 1-2 minutes unused (tuner default interval 60 s since 2026-12-08, was 300 s), the tuner repacks them with zstd in the background. The same data then needs **29 % less RAM** (65 → 46 MiB in the test), i.e. roughly 300 MiB freed per 1 GiB of swapped apps – more apps survive while a Switch or PS2 emulator uses most of the memory. Recently used pages stay in the fast format. Live on the Thor: zram 139 → 112 MiB (−19 %) after the first recompression pass |
| Security | **Baseband-guard** | Even a root app cannot overwrite the modem/bootloader partitions by accident |
| Root | **KernelSU-Next** | Root and the tuner module without patching `init_boot` |

All numbers were measured on the Thor (`device/baseline/FINDINGS.md`). Measured and **not**
adopted because they brought nothing measurable: other zstd levels, I/O scheduler
(bfq/mq-deadline/none within 3 %), transparent huge pages in Skyrim/Winlator, Wi-Fi
low-latency mode. LZ4 v1.11.1 is included since v1.2.0 but gives no measurable gain
(decompression is only ~17 % of a zram swap-in). A review of the remaining options (A715
erratum workaround, thermal-engine, vendor modules, newer kernels, system tweaks) found
nothing with a measurable gain; details in FINDINGS.md.

**Best zram combination** (all 5 available algorithms and their pairings, 6 workload models):
`lzo-rle` + zstd recompression. `lzo` = `lzo-rle`; `lz4` reads fresh pages 5–10 % faster but
compresses 1–7 % worse; `deflate` compresses at most 1 % better than zstd but writes 4–8× and
reads 1.6× slower, also as recompression algorithm. There is no newer `lzo-rle`: mainline
`lib/lzo` has only had safety fixes since 5.15, upstream LZO is still 2.10 (2017).

## Usable memory by workload (model, measured on the Thor)
512 MiB samples mixed from real data on the device (app memory, Wine/x86 and ARM64 code,
already-compressed data as worst case); `scripts/zram_scenarios.sh`. RAM 7.0 GiB + full zram:

| Workload (assumed mix) | Stock: lzo-rle 4G | lzo-rle 6G | zstd 6G | v1.1.0: lzo-rle + zstd recompression 6G |
|---|---|---|---|---|
| PC game in Winlator/DroidDeck | 9.2 GiB | 10.3 GiB | 10.6 GiB | 10.3 → 10.6 GiB |
| Switch game in Eden | 8.5 GiB | 9.1 GiB* | 9.4 GiB* | 9.1 → 9.4 GiB* |
| PS2/3DS/RetroArch | 9.9 GiB | 11.3 GiB | 11.6 GiB | 11.3 → 11.6 GiB |
| Android game | 9.0 GiB | 9.9 GiB | 10.2 GiB | 9.9 → 10.2 GiB |
| Background apps (2nd screen) | 10.5 GiB | 12.2 GiB | 12.4 GiB | 12.2 → 12.4 GiB |

\* zram reaches its RAM cap (50 % = 3.5 GiB) first. "→": after 5 min unused. Swap-in of
recompressed pages is as slow as zstd (Winlator sample: lzo-rle 391 ms, mix 518 ms,
zstd 684 ms per 512 MiB); swap-out stays as fast as lzo-rle. GPU textures (kgsl) are never
swapped and are not part of these numbers. Most of the gain comes from 6G instead of 4G
(`ZRAM_SIZE=6G`).

## Build options
`build.yml` inputs; every build passes the CRC and config gates.
| Input | Content | Default |
|---|---|---|
| `zstd` | zstd 1.5.7 library from Linux v6.15, plus `zstd.level`/`page_hint` parameters | on (v1.1.0) |
| `zram_recomp` | zram driver from android15-6.6 (multi-compression, recompression), zram/zsmalloc built in, synchronous swap path kept | on (v1.1.0) |
| `lz4` | LZ4 v1.11.1 (was 1.8.3/1.7.3), from the lib/lz4 v3 patch series that is still under upstream review | on (v1.2.0): works, data intact, no measurable gain on the Thor, kept because it does no harm |

## Releases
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

## Install (unlocked bootloader, stock Android 13 only)
1. Back up your own stock `boot` of the active slot first (keep it on your PC).
2. Check the download: `sha256sum -c SHA256SUMS`.
3. Test without writing anything: `adb reboot bootloader`, then `fastboot boot boot.img`.
4. If everything works: `fastboot getvar current-slot`, then `fastboot flash boot_<slot> boot.img`.
5. Install the KernelSU-Next manager, then `thor-tuner-*.zip` as a module.

Back to stock: `fastboot flash boot_<slot> <your-stock-boot.img>`. Only `boot` is changed;
`init_boot`, `vendor_boot`, `dtbo` and `vbmeta` stay stock.

## Optional: free the unused modem memory (vendor_boot)
The Thor uses the modem-less SoC variant, but its device tree reserves 315 MiB for the modem.
`scripts/patch_vendor_boot_dtb.py` disables these reservations in your own `vendor_boot` dump
(+314 MiB MemTotal, measured). This changes `vendor_boot`; back it up first and keep a USB cable
ready. Details and the exact command: `device/baseline/FINDINGS.md` (modem carve-outs).

## Recommended keyboard: Unexpected Keyboard
Gboard keeps 100-200 MB as a protected process. Unexpected Keyboard (F-Droid) needs about
15 MB and, unlike HeliBoard and Simple Keyboard, works on the lower screen. A compact QWERTZ
layout and the complete settings are in `companion/unexpected-keyboard/` (manual steps or
`apply.sh` with root).

## Approach
- Every assumption is measured on the device first (`device/baseline/`).
- Stock vendor modules must load unchanged: CI gates check the build against the CRCs
  imported by all 600 stock `.ko` files (`scripts/check_module_crcs.py`).
- Builds run only in GitHub Actions; before the long build, `scripts/precheck_changed.sh`
  compiles every changed directory (and every user of a changed header) with `make -k`, so one
  run reports all compile errors. Every kernel is tested with `fastboot boot` (RAM only)
  before anything is flashed.
- Benchmarks on the device: `scripts/zram_bench.sh` (fixed sample), `scripts/zram_scenarios.sh`
  (workload models, any algorithm list), `scripts/zram_workload.sh <package>` (memory of a
  running app).

## Key finding
The AYN stock kernel is **not** a plain Google GKI: it extends `struct mmc_host` and has
different CRCs for the wakeup-source API. A stock Google GKI image therefore cannot load the
SD-card, Wi-Fi, USB and charger modules. See `device/baseline/FINDINGS.md`.

## Layout
- `device/baseline/` – stock kernel config, module lists, module CRC reference, findings
- `scripts/` – build, gate and benchmark tools
- `configs/` – config fragments and the config-gate allowlist
- `patches/` – vendored upstream patches with SHA256SUMS
- `companion/thor-tuner/` – KernelSU tuner module
- `companion/unexpected-keyboard/` – recommended keyboard layout and settings
- `.github/workflows/` – kernel build (`build.yml`), weekly upstream check (`update-check.yml`)

## Disclaimer
Flashing custom kernels can brick your device. Use at your own risk; keep backups.
