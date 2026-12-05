# ayn-thor-gki

KMI-safe GKI 2.0 kernel (`android13-5.15`, KMI generation 8) for the **AYN Thor**
(Snapdragon 8 Gen 2 / SM8550 `kalama`) running **stock Android 13**, tuned for gaming,
emulation (Winlator, DroidDeck, console emulators) and game streaming.

> Status: v1.0.0 – in daily use on the author's Thor (stock Android 13, slot a).

## What is in it
- ACK `android13-5.15` (5.15.223), built with AOSP Clang 24.0.1 (r639965), ThinLTO
- AYN compatibility: `struct mmc_host` field, wakeup.c CRCs, no of/address "default-flags" bus
  (needed for PCIe/Wi-Fi) – all stock vendor modules load unchanged
- KernelSU-Next v3.4.2 built in (manager: `KernelSU_Next_v3.4.2_33355-release.apk`)
- NTSync (`/dev/ntsync`) for Wine/Proton (remove `WINEESYNC` from the Winlator container env)
- MGLRU enabled by default
- Baseband-guard LSM (blocks writes to firmware/modem partitions from root shells)
- `thor-tuner` KernelSU module: `vm.max_map_count=2147483642`, optional zram algorithm,
  size and RAM cap (`/data/adb/thor-tuner.conf`); everything else was measured and gave no
  gain (FINDINGS.md)

## What the improvements do, in practice
| Area | Improvement | What you notice |
|---|---|---|
| PC games (Winlator, DroidDeck) | **NTSync** | Wine/Proton synchronise their threads through a real kernel driver instead of emulating it – smoother frame pacing in heavily multi-threaded games |
| PC games | **`vm.max_map_count` raised** | Games that create very many memory mappings (common under Proton) no longer crash with "out of memory" while plenty of RAM is free |
| Dual screen / multitasking | **MGLRU** | When RAM gets tight the kernel picks what was really unused longest – meant to keep e.g. the emulator on the top screen and a guide or Discord on the bottom screen loaded (no clean stock comparison measured) |
| RAM (zram) | **zstd 1.5.7** (was 1.3.1 from 2017) | Same compression, but packing memory is **22 % faster** and unpacking **12 % faster** – switching back to a parked app is quicker |
| RAM (zram) | **Recompression** (kernel 6.2+ feature, backported) | Apps are swapped out with the fast `lzo-rle`; after 5 minutes unused, the tuner repacks them with zstd in the background. The same data then needs **29 % less RAM** (65 → 46 MiB in the test), i.e. roughly 300 MiB freed per 1 GiB of swapped apps – more apps survive while a Switch or PS2 emulator uses most of the memory. Recently used pages stay in the fast format |
| Security | **Baseband-guard** | Even a root app cannot overwrite the modem/bootloader partitions by accident |
| Root | **KernelSU-Next** | Root and the tuner module without patching `init_boot` |

All numbers were measured on the Thor (`device/baseline/FINDINGS.md`). Measured and **not**
adopted because they brought nothing measurable: other zstd levels, I/O scheduler
(bfq/mq-deadline/none within 3 %), transparent huge pages in Skyrim/Winlator, Wi-Fi
low-latency mode.

## In development (build options, not yet in a release)
`build.yml` inputs, all `off` by default; every build passes the CRC and config gates.
| Input | Content | Status |
|---|---|---|
| `zstd` | zstd 1.5.7 library from Linux v6.15, plus `zstd.level`/`page_hint` parameters | RAM-boot tested, benchmarked |
| `zram_recomp` | zram driver from android15-6.6 (multi-compression, recompression), zram/zsmalloc built in, synchronous swap path kept | RAM-boot tested, benchmarked |
| `lz4` | LZ4 v1.11.1 (was 1.8.3/1.7.3), from the lib/lz4 v3 patch series that is still under upstream review; upstream reports 13-27 % faster 4K decompression | **experimental**, being measured |

`thor-tuner` v0.2.0 (draft) adds `ZRAM_RECOMP_ALGORITHM` and `ZRAM_RECOMP_INTERVAL` for the
recompression mode.

## Install (unlocked bootloader, stock Android 13 only)
1. Back up your own stock `boot` of the active slot first (keep it on your PC).
2. Check the download: `sha256sum -c SHA256SUMS`.
3. Test without writing anything: `adb reboot bootloader`, then `fastboot boot boot.img`.
4. If everything works: `fastboot getvar current-slot`, then `fastboot flash boot_<slot> boot.img`.
5. Install the KernelSU-Next manager, then `thor-tuner-*.zip` as a module.

Back to stock: `fastboot flash boot_<slot> <your-stock-boot.img>`. Only `boot` is changed;
`init_boot`, `vendor_boot`, `dtbo` and `vbmeta` stay stock.

## Approach
- Every assumption is measured on the device first (`device/baseline/`).
- Stock vendor modules must load unchanged: CI gates check the build against the CRCs
  imported by all 600 stock `.ko` files (`scripts/check_module_crcs.py`).
- Builds run only in GitHub Actions; every kernel is tested with `fastboot boot` (RAM only)
  before anything is flashed.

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
- `.github/workflows/` – kernel build (`build.yml`), weekly upstream check (`update-check.yml`)

## Disclaimer
Flashing custom kernels can brick your device. Use at your own risk; keep backups.
